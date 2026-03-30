#!/bin/bash

# 日志解析工具 log-parser-cli.sh
# 功能：大日志文件快速读取与关键词筛选、时间范围过滤、统计分析

set -o pipefail

VERSION="1.0.0"
SCRIPT_NAME=$(basename "$0")

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# 全局变量
LOG_FILE=""
KEYWORD=""
START_TIME=""
END_TIME=""
OUTPUT_FILE=""
CASE_INSENSITIVE=0
SHOW_STATS=1
TIME_FORMAT="%Y-%m-%d %H:%M:%S"

# 显示帮助信息
show_help() {
    cat << EOF
${GREEN}日志解析工具 v${VERSION}${NC}

用法: ${SCRIPT_NAME} [选项] <日志文件>

选项:
    -k, --keyword <关键词>    要搜索的关键词（支持正则表达式）
    -s, --start <时间>        开始时间 (格式: YYYY-MM-DD HH:MM:SS 或 YYYY-MM-DD)
    -e, --end <时间>          结束时间 (格式: YYYY-MM-DD HH:MM:SS 或 YYYY-MM-DD)
    -o, --output <文件>       将结果输出到指定文件
    -i, --ignore-case         忽略大小写
    -n, --no-stats            不显示统计信息
    -h, --help                显示帮助信息
    -v, --version             显示版本信息

示例:
    # 搜索包含"error"的日志
    ${SCRIPT_NAME} -k "error" app.log
    
    # 搜索特定时间范围内包含"error"的日志
    ${SCRIPT_NAME} -k "error" -s "2024-01-01 00:00:00" -e "2024-01-02 00:00:00" app.log
    
    # 将结果导出到文件
    ${SCRIPT_NAME} -k "error" -o errors.txt app.log
    
    # 忽略大小写搜索
    ${SCRIPT_NAME} -k "error" -i app.log
EOF
}

# 显示版本信息
show_version() {
    echo "${GREEN}日志解析工具 v${VERSION}${NC}"
}

# 错误提示
error_msg() {
    echo -e "${RED}错误: $1${NC}" >&2
}

# 警告提示
warn_msg() {
    echo -e "${YELLOW}警告: $1${NC}" >&2
}

# 信息提示
info_msg() {
    echo -e "${BLUE}信息: $1${NC}" >&2
}

# 检查依赖命令
check_dependencies() {
    local deps=("grep" "awk" "sed" "date" "wc")
    for dep in "${deps[@]}"; do
        if ! command -v "$dep" &> /dev/null; then
            error_msg "缺少依赖命令: $dep"
            exit 1
        fi
    done
}

# 验证文件是否存在且可读
validate_file() {
    local file="$1"
    if [ ! -f "$file" ]; then
        error_msg "文件不存在: $file"
        return 1
    fi
    if [ ! -r "$file" ]; then
        error_msg "文件不可读: $file"
        return 1
    fi
    return 0
}

# 解析时间字符串为时间戳
parse_time() {
    local time_str="$1"
    local timestamp
    
    if [[ "$time_str" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
        time_str="${time_str} 00:00:00"
    fi
    
    if timestamp=$(date -j -f "%Y-%m-%d %H:%M:%S" "$time_str" +"%s" 2>/dev/null); then
        echo "$timestamp"
        return 0
    elif timestamp=$(date -d "$time_str" +"%s" 2>/dev/null); then
        echo "$timestamp"
        return 0
    else
        return 1
    fi
}

# 从日志行中提取时间戳
extract_timestamp() {
    local line="$1"
    local timestamp
    
    if [[ "$line" =~ ([0-9]{4}-[0-9]{2}-[0-9]{2}[[:space:]][0-9]{2}:[0-9]{2}:[0-9]{2}) ]]; then
        timestamp=$(parse_time "${BASH_REMATCH[1]}")
        echo "$timestamp"
        return 0
    fi
    
    if [[ "$line" =~ ([0-9]{2}/[A-Za-z]{3}/[0-9]{4}:[0-9]{2}:[0-9]{2}:[0-9]{2}) ]]; then
        if timestamp=$(date -j -f "%d/%b/%Y:%H:%M:%S" "${BASH_REMATCH[1]}" +"%s" 2>/dev/null); then
            echo "$timestamp"
            return 0
        fi
    fi
    
    if [[ "$line" =~ ^[0-9]{10}(\.[0-9]+)? ]]; then
        echo "${BASH_REMATCH[1]%.*}"
        return 0
    fi
    
    return 1
}

# 检查日志行是否在时间范围内
is_in_time_range() {
    local line="$1"
    local start_ts="$2"
    local end_ts="$3"
    
    local line_ts
    line_ts=$(extract_timestamp "$line")
    if [ $? -ne 0 ]; then
        return 2
    fi
    
    if [ -n "$start_ts" ] && [ "$line_ts" -lt "$start_ts" ]; then
        return 1
    fi
    
    if [ -n "$end_ts" ] && [ "$line_ts" -gt "$end_ts" ]; then
        return 1
    fi
    
    return 0
}

# 统计错误行数
count_errors() {
    local file="$1"
    grep -ciE "error|exception|fatal|critical" "$file" 2>/dev/null || echo 0
}

# 主过滤逻辑
filter_logs() {
    local file="$1"
    local keyword="$2"
    local start_ts="$3"
    local end_ts="$4"
    local output="$5"
    
    local grep_opt=""
    [ $CASE_INSENSITIVE -eq 1 ] && grep_opt="-i"
    
    local temp_file
    temp_file=$(mktemp)
    
    local matched=0
    local total_processed=0
    local no_time_count=0
    
    if [ -n "$keyword" ]; then
        info_msg "正在搜索关键词: $keyword"
    fi
    
    while IFS= read -r line || [ -n "$line" ]; do
        ((total_processed++))
        
        if [ -n "$start_ts" ] || [ -n "$end_ts" ]; then
            is_in_time_range "$line" "$start_ts" "$end_ts"
            local time_check_result=$?
            if [ $time_check_result -eq 1 ]; then
                continue
            elif [ $time_check_result -eq 2 ]; then
                ((no_time_count++))
            fi
        fi
        
        if [ -n "$keyword" ]; then
            if echo "$line" | grep -q $grep_opt -E -- "$keyword"; then
                ((matched++))
                echo "$line"
                echo "$line" >> "$temp_file"
            fi
        else
            ((matched++))
            echo "$line"
            echo "$line" >> "$temp_file"
        fi
    done < "$file"
    
    if [ $SHOW_STATS -eq 1 ]; then
        echo "---"
        echo "统计信息:"
        echo "  总行数: $total_processed"
        echo "  匹配行数: $matched"
        
        local error_count
        if [ -n "$keyword" ]; then
            error_count=$(grep -ciE "error|exception|fatal|critical" "$temp_file" 2>/dev/null || echo 0)
        else
            error_count=$(count_errors "$file")
        fi
        echo "  错误行数: $error_count"
        
        if [ $no_time_count -gt 0 ]; then
            warn_msg "$no_time_count 行无法识别时间戳，已包含在结果中"
        fi
    fi
    
    if [ -n "$output" ]; then
        cp "$temp_file" "$output"
        info_msg "结果已导出到: $output"
    fi
    
    rm -f "$temp_file"
    
    return 0
}

# 解析命令行参数
parse_args() {
    while [ $# -gt 0 ]; do
        case "$1" in
            -k|--keyword)
                if [ -z "${2:-}" ]; then
                    error_msg "关键词参数需要值"
                    return 1
                fi
                KEYWORD="$2"
                shift 2
                ;;
            -s|--start)
                if [ -z "${2:-}" ]; then
                    error_msg "开始时间参数需要值"
                    return 1
                fi
                START_TIME="$2"
                shift 2
                ;;
            -e|--end)
                if [ -z "${2:-}" ]; then
                    error_msg "结束时间参数需要值"
                    return 1
                fi
                END_TIME="$2"
                shift 2
                ;;
            -o|--output)
                if [ -z "${2:-}" ]; then
                    error_msg "输出文件参数需要值"
                    return 1
                fi
                OUTPUT_FILE="$2"
                shift 2
                ;;
            -i|--ignore-case)
                CASE_INSENSITIVE=1
                shift
                ;;
            -n|--no-stats)
                SHOW_STATS=0
                shift
                ;;
            -h|--help)
                show_help
                exit 0
                ;;
            -v|--version)
                show_version
                exit 0
                ;;
            -*)
                error_msg "未知选项: $1"
                show_help
                return 1
                ;;
            *)
                if [ -z "$LOG_FILE" ]; then
                    LOG_FILE="$1"
                else
                    error_msg "多余的参数: $1"
                    return 1
                fi
                shift
                ;;
        esac
    done
    
    return 0
}

# 主函数
main() {
    check_dependencies
    
    parse_args "$@"
    if [ $? -ne 0 ]; then
        exit 1
    fi
    
    if [ -z "$LOG_FILE" ]; then
        error_msg "未指定日志文件"
        show_help
        exit 1
    fi
    
    validate_file "$LOG_FILE" || exit 1
    
    if [ -z "$KEYWORD" ] && [ -z "$START_TIME" ] && [ -z "$END_TIME" ]; then
        warn_msg "未指定关键词或时间范围，将显示所有日志内容"
    fi
    
    local start_ts=""
    local end_ts=""
    
    if [ -n "$START_TIME" ]; then
        start_ts=$(parse_time "$START_TIME")
        if [ $? -ne 0 ]; then
            error_msg "无效的开始时间格式: $START_TIME"
            error_msg "请使用格式: YYYY-MM-DD 或 YYYY-MM-DD HH:MM:SS"
            exit 1
        fi
    fi
    
    if [ -n "$END_TIME" ]; then
        end_ts=$(parse_time "$END_TIME")
        if [ $? -ne 0 ]; then
            error_msg "无效的结束时间格式: $END_TIME"
            error_msg "请使用格式: YYYY-MM-DD 或 YYYY-MM-DD HH:MM:SS"
            exit 1
        fi
    fi
    
    if [ -n "$start_ts" ] && [ -n "$end_ts" ] && [ "$start_ts" -gt "$end_ts" ]; then
        error_msg "开始时间不能晚于结束时间"
        exit 1
    fi
    
    info_msg "正在处理日志文件: $LOG_FILE"
    
    filter_logs "$LOG_FILE" "$KEYWORD" "$start_ts" "$end_ts" "$OUTPUT_FILE"
    local exit_code=$?
    
    if [ $exit_code -eq 0 ]; then
        echo ""
        info_msg "处理完成!"
    else
        error_msg "处理失败!"
    fi
    
    exit $exit_code
}

main "$@"