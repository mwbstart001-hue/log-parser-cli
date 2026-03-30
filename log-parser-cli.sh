#!/bin/bash

set -o pipefail

VERSION="1.0.0"
SCRIPT_NAME="log-parser-cli"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

show_version() {
    echo "${SCRIPT_NAME} version ${VERSION}"
}

show_help() {
    cat << EOF
用法: ${SCRIPT_NAME} [选项]

日志提取分析工具 - 快速读取大日志文件并进行关键词筛选

必需选项:
  -f, --file <文件路径>          指定要分析的日志文件路径

筛选选项:
  -k, --keyword <关键词>         搜索关键词 (支持多个，用逗号分隔)
  --start-time <时间>            开始时间 (格式: YYYY-MM-DD 或 YYYY-MM-DD HH:MM:SS)
  --end-time <时间>              结束时间 (格式: YYYY-MM-DD 或 YYYY-MM-DD HH:MM:SS)
  -l, --level <级别>             日志级别筛选 (ERROR, WARN, INFO, DEBUG)

输出选项:
  -o, --output <文件路径>        将结果导出到指定文件
  -n, --lines <数量>             限制输出行数 (默认: 显示全部)
  --no-stats                     不显示统计信息
  --only-stats                   只显示统计信息，不输出匹配内容

其他选项:
  -h, --help                     显示此帮助信息
  -v, --version                  显示版本信息
  --verbose                      显示详细处理信息

示例:
  # 搜索包含 "error" 的日志行
  ${SCRIPT_NAME} -f /var/log/app.log -k error

  # 搜索多个关键词并导出结果
  ${SCRIPT_NAME} -f app.log -k "error,exception,fail" -o result.txt

  # 按时间范围筛选
  ${SCRIPT_NAME} -f app.log --start-time "2024-01-01" --end-time "2024-01-31"

  # 筛选 ERROR 级别日志
  ${SCRIPT_NAME} -f app.log -l ERROR

  # 组合使用
  ${SCRIPT_NAME} -f app.log -k "timeout" --start-time "2024-01-01 00:00:00" -l ERROR -o errors.txt

EOF
}

log_info() {
    [[ $VERBOSE -eq 1 ]] && echo -e "${BLUE}[INFO]${NC} $1" >&2
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1" >&2
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1" >&2
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1" >&2
}

validate_file() {
    local file="$1"
    if [[ ! -e "$file" ]]; then
        log_error "文件不存在: $file"
        exit 1
    fi
    if [[ ! -f "$file" ]]; then
        log_error "不是有效文件: $file"
        exit 1
    fi
    if [[ ! -r "$file" ]]; then
        log_error "文件不可读: $file"
        exit 1
    fi
}

validate_time_format() {
    local time_str="$1"
    local time_type="$2"
    
    if [[ "$time_str" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
        return 0
    elif [[ "$time_str" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}:[0-9]{2}$ ]]; then
        return 0
    else
        log_error "无效的${time_type}格式: $time_str"
        log_error "支持的格式: YYYY-MM-DD 或 YYYY-MM-DD HH:MM:SS"
        exit 1
    fi
}

convert_time_to_seconds() {
    local time_str="$1"
    if [[ "$time_str" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
        date -j -f "%Y-%m-%d" "$time_str" "+%s" 2>/dev/null || date -d "$time_str" "+%s" 2>/dev/null
    else
        date -j -f "%Y-%m-%d %H:%M:%S" "$time_str" "+%s" 2>/dev/null || date -d "$time_str" "+%s" 2>/dev/null
    fi
}

extract_time_from_line() {
    local line="$1"
    local time_pattern="([0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2})"
    if [[ "$line" =~ $time_pattern ]]; then
        echo "${BASH_REMATCH[1]}"
    else
        echo ""
    fi
}

is_line_in_time_range() {
    local line="$1"
    local line_time
    
    line_time=$(extract_time_from_line "$line")
    
    if [[ -z "$line_time" ]]; then
        return 0
    fi
    
    local line_seconds
    line_seconds=$(convert_time_to_seconds "$line_time")
    
    if [[ -n "$START_TIME_SECONDS" && -n "$END_TIME_SECONDS" ]]; then
        if [[ $line_seconds -ge $START_TIME_SECONDS && $line_seconds -le $END_TIME_SECONDS ]]; then
            return 0
        else
            return 1
        fi
    elif [[ -n "$START_TIME_SECONDS" ]]; then
        if [[ $line_seconds -ge $START_TIME_SECONDS ]]; then
            return 0
        else
            return 1
        fi
    elif [[ -n "$END_TIME_SECONDS" ]]; then
        if [[ $line_seconds -le $END_TIME_SECONDS ]]; then
            return 0
        else
            return 1
        fi
    fi
    
    return 0
}

parse_arguments() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -f|--file)
                if [[ -z "$2" || "$2" == -* ]]; then
                    log_error "选项 $1 需要一个参数"
                    exit 1
                fi
                LOG_FILE="$2"
                shift 2
                ;;
            -k|--keyword)
                if [[ -z "$2" || "$2" == -* ]]; then
                    log_error "选项 $1 需要一个参数"
                    exit 1
                fi
                KEYWORDS="$2"
                shift 2
                ;;
            --start-time)
                if [[ -z "$2" || "$2" == -* ]]; then
                    log_error "选项 $1 需要一个参数"
                    exit 1
                fi
                START_TIME="$2"
                shift 2
                ;;
            --end-time)
                if [[ -z "$2" || "$2" == -* ]]; then
                    log_error "选项 $1 需要一个参数"
                    exit 1
                fi
                END_TIME="$2"
                shift 2
                ;;
            -l|--level)
                if [[ -z "$2" || "$2" == -* ]]; then
                    log_error "选项 $1 需要一个参数"
                    exit 1
                fi
                LOG_LEVEL=$(echo "$2" | tr '[:lower:]' '[:upper:]')
                shift 2
                ;;
            -o|--output)
                if [[ -z "$2" || "$2" == -* ]]; then
                    log_error "选项 $1 需要一个参数"
                    exit 1
                fi
                OUTPUT_FILE="$2"
                shift 2
                ;;
            -n|--lines)
                if [[ -z "$2" || "$2" == -* ]]; then
                    log_error "选项 $1 需要一个参数"
                    exit 1
                fi
                MAX_LINES="$2"
                shift 2
                ;;
            --no-stats)
                NO_STATS=1
                shift
                ;;
            --only-stats)
                ONLY_STATS=1
                shift
                ;;
            -v|--version)
                show_version
                exit 0
                ;;
            -h|--help)
                show_help
                exit 0
                ;;
            --verbose)
                VERBOSE=1
                shift
                ;;
            -*)
                log_error "未知选项: $1"
                echo "使用 -h 或 --help 查看帮助信息"
                exit 1
                ;;
            *)
                log_error "未知参数: $1"
                exit 1
                ;;
        esac
    done
}

validate_arguments() {
    if [[ -z "$LOG_FILE" ]]; then
        log_error "必须指定日志文件 (-f, --file)"
        echo "使用 -h 或 --help 查看帮助信息"
        exit 1
    fi
    
    validate_file "$LOG_FILE"
    
    if [[ -n "$START_TIME" ]]; then
        validate_time_format "$START_TIME" "开始时间"
        START_TIME_SECONDS=$(convert_time_to_seconds "$START_TIME")
    fi
    
    if [[ -n "$END_TIME" ]]; then
        validate_time_format "$END_TIME" "结束时间"
        END_TIME_SECONDS=$(convert_time_to_seconds "$END_TIME")
    fi
    
    if [[ -n "$START_TIME_SECONDS" && -n "$END_TIME_SECONDS" ]]; then
        if [[ $START_TIME_SECONDS -gt $END_TIME_SECONDS ]]; then
            log_error "开始时间不能晚于结束时间"
            exit 1
        fi
    fi
    
    if [[ -n "$LOG_LEVEL" ]]; then
        case "$LOG_LEVEL" in
            ERROR|WARN|INFO|DEBUG)
                ;;
            *)
                log_error "无效的日志级别: $LOG_LEVEL"
                log_error "支持的级别: ERROR, WARN, INFO, DEBUG"
                exit 1
                ;;
        esac
    fi
    
    if [[ -n "$OUTPUT_FILE" ]]; then
        local output_dir
        output_dir=$(dirname "$OUTPUT_FILE")
        if [[ ! -d "$output_dir" ]]; then
            log_error "输出目录不存在: $output_dir"
            exit 1
        fi
        if [[ -e "$OUTPUT_FILE" && ! -w "$OUTPUT_FILE" ]]; then
            log_error "输出文件不可写: $OUTPUT_FILE"
            exit 1
        fi
    fi
    
    if [[ -n "$MAX_LINES" ]]; then
        if ! [[ "$MAX_LINES" =~ ^[0-9]+$ ]]; then
            log_error "行数限制必须是正整数: $MAX_LINES"
            exit 1
        fi
    fi
}

build_search_pattern() {
    local pattern=""
    
    if [[ -n "$KEYWORDS" ]]; then
        IFS=',' read -ra KEYWORD_ARRAY <<< "$KEYWORDS"
        local first=1
        for kw in "${KEYWORD_ARRAY[@]}"; do
            kw=$(echo "$kw" | xargs)
            if [[ $first -eq 1 ]]; then
                pattern="$kw"
                first=0
            else
                pattern="$pattern|$kw"
            fi
        done
    fi
    
    if [[ -n "$LOG_LEVEL" ]]; then
        if [[ -n "$pattern" ]]; then
            pattern="$pattern|$LOG_LEVEL"
        else
            pattern="$LOG_LEVEL"
        fi
    fi
    
    echo "$pattern"
}

process_log() {
    local pattern
    pattern=$(build_search_pattern)
    
    local total_lines=0
    local matched_lines=0
    local error_lines=0
    local output_buffer=""
    local current_lines=0
    
    log_info "开始处理日志文件: $LOG_FILE"
    log_info "搜索模式: $pattern"
    
    while IFS= read -r line || [[ -n "$line" ]]; do
        ((total_lines++))
        
        local match=1
        local has_error=0
        
        if [[ -n "$pattern" ]]; then
            if echo "$line" | grep -qiE "$pattern"; then
                match=0
            else
                match=1
            fi
        fi
        
        if echo "$line" | grep -qiE "error|exception|fail|critical"; then
            has_error=1
        fi
        
        if [[ $has_error -eq 1 ]]; then
            ((error_lines++))
        fi
        
        if [[ $match -eq 0 ]]; then
            if is_line_in_time_range "$line"; then
                ((matched_lines++))
                
                if [[ $ONLY_STATS -ne 1 ]]; then
                    if [[ -n "$MAX_LINES" && $current_lines -ge $MAX_LINES ]]; then
                        continue
                    fi
                    
                    if [[ -n "$OUTPUT_FILE" ]]; then
                        output_buffer="${output_buffer}${line}"$'\n'
                    else
                        echo "$line"
                    fi
                    ((current_lines++))
                fi
            fi
        fi
        
    done < "$LOG_FILE"
    
    if [[ -n "$OUTPUT_FILE" && -n "$output_buffer" ]]; then
        echo -n "$output_buffer" > "$OUTPUT_FILE"
        log_success "结果已导出到: $OUTPUT_FILE"
    fi
    
    if [[ $NO_STATS -ne 1 ]]; then
        echo "" >&2
        echo -e "${GREEN}========== 统计信息 ==========${NC}" >&2
        echo -e "总行数:     ${BLUE}$total_lines${NC}" >&2
        echo -e "匹配行数:   ${BLUE}$matched_lines${NC}" >&2
        echo -e "错误行数:   ${RED}$error_lines${NC}" >&2
        if [[ $total_lines -gt 0 ]]; then
            local match_percent
            match_percent=$(awk "BEGIN {printf \"%.2f\", ($matched_lines/$total_lines)*100}")
            local error_percent
            error_percent=$(awk "BEGIN {printf \"%.2f\", ($error_lines/$total_lines)*100}")
            echo -e "匹配率:     ${YELLOW}${match_percent}%${NC}" >&2
            echo -e "错误率:     ${YELLOW}${error_percent}%${NC}" >&2
        fi
        echo -e "${GREEN}==============================${NC}" >&2
    fi
    
    log_info "处理完成"
}

main() {
    LOG_FILE=""
    KEYWORDS=""
    START_TIME=""
    END_TIME=""
    LOG_LEVEL=""
    OUTPUT_FILE=""
    MAX_LINES=""
    NO_STATS=0
    ONLY_STATS=0
    VERBOSE=0
    START_TIME_SECONDS=""
    END_TIME_SECONDS=""
    
    parse_arguments "$@"
    validate_arguments
    process_log
}

main "$@"
