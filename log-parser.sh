#!/bin/bash

# =============================================================================
# 日志提取分析工具 - log-parser.sh
# 功能：大日志文件快速读取与关键词筛选
# 支持：指定文件、关键词、时间范围，自动提取并统计匹配内容
# =============================================================================

set -e

# 版本信息
VERSION="1.0.0"
SCRIPT_NAME="log-parser"

# 默认配置
OUTPUT_FILE=""
KEYWORD=""
START_TIME=""
END_TIME=""
LOG_FILE=""
SHOW_STATS=true
CASE_SENSITIVE=false

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# =============================================================================
# 帮助信息
# =============================================================================
show_help() {
    cat << EOF
日志提取分析工具 v${VERSION}

用法: ${SCRIPT_NAME} -f <日志文件> [选项]

必需参数:
  -f, --file <文件>          指定要分析的日志文件路径

可选参数:
  -k, --keyword <关键词>     筛选包含指定关键词的日志行
  -s, --start <时间>         起始时间范围 (格式: YYYY-MM-DD HH:MM:SS 或 YYYY-MM-DD)
  -e, --end <时间>           结束时间范围 (格式: YYYY-MM-DD HH:MM:SS 或 YYYY-MM-DD)
  -o, --output <文件>        将结果导出到指定文件
  -i, --case-sensitive       区分大小写匹配 (默认不区分)
  --no-stats                 不显示统计信息
  -h, --help                 显示此帮助信息
  -v, --version              显示版本信息

示例:
  ${SCRIPT_NAME} -f /var/log/app.log
  ${SCRIPT_NAME} -f app.log -k "ERROR"
  ${SCRIPT_NAME} -f app.log -k "timeout" -s "2024-01-01" -e "2024-01-31"
  ${SCRIPT_NAME} -f app.log -k "Exception" -o error_report.txt

EOF
}

# =============================================================================
# 错误输出函数
# =============================================================================
error_exit() {
    echo -e "${RED}错误: $1${NC}" >&2
    exit 1
}

warn() {
    echo -e "${YELLOW}警告: $1${NC}" >&2
}

info() {
    echo -e "${BLUE}信息: $1${NC}"
}

success() {
    echo -e "${GREEN}成功: $1${NC}"
}

# =============================================================================
# 参数解析
# =============================================================================
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -f|--file)
                LOG_FILE="$2"
                shift 2
                ;;
            -k|--keyword)
                KEYWORD="$2"
                shift 2
                ;;
            -s|--start)
                START_TIME="$2"
                shift 2
                ;;
            -e|--end)
                END_TIME="$2"
                shift 2
                ;;
            -o|--output)
                OUTPUT_FILE="$2"
                shift 2
                ;;
            -i|--case-sensitive)
                CASE_SENSITIVE=true
                shift
                ;;
            --no-stats)
                SHOW_STATS=false
                shift
                ;;
            -h|--help)
                show_help
                exit 0
                ;;
            -v|--version)
                echo "${SCRIPT_NAME} version ${VERSION}"
                exit 0
                ;;
            *)
                error_exit "未知参数: $1"
                ;;
        esac
    done
}

# =============================================================================
# 参数校验
# =============================================================================
validate_args() {
    # 检查日志文件是否指定
    if [[ -z "$LOG_FILE" ]]; then
        error_exit "必须指定日志文件路径，使用 -f 或 --file 参数"
    fi

    # 检查日志文件是否存在
    if [[ ! -f "$LOG_FILE" ]]; then
        error_exit "日志文件不存在: $LOG_FILE"
    fi

    # 检查日志文件是否可读
    if [[ ! -r "$LOG_FILE" ]]; then
        error_exit "无法读取日志文件 (权限不足): $LOG_FILE"
    fi

    # 检查时间格式
    if [[ -n "$START_TIME" ]]; then
        if ! validate_time_format "$START_TIME"; then
            error_exit "起始时间格式无效: $START_TIME (支持格式: YYYY-MM-DD 或 YYYY-MM-DD HH:MM:SS)"
        fi
    fi

    if [[ -n "$END_TIME" ]]; then
        if ! validate_time_format "$END_TIME"; then
            error_exit "结束时间格式无效: $END_TIME (支持格式: YYYY-MM-DD 或 YYYY-MM-DD HH:MM:SS)"
        fi
    fi

    # 检查时间范围逻辑
    if [[ -n "$START_TIME" && -n "$END_TIME" ]]; then
        local start_ts=$(date -j -f "%Y-%m-%d %H:%M:%S" "$START_TIME 00:00:00" "+%s" 2>/dev/null || date -j -f "%Y-%m-%d %H:%M:%S" "$START_TIME" "+%s" 2>/dev/null)
        local end_ts=$(date -j -f "%Y-%m-%d %H:%M:%S" "$END_TIME 23:59:59" "+%s" 2>/dev/null || date -j -f "%Y-%m-%d %H:%M:%S" "$END_TIME" "+%s" 2>/dev/null)
        
        if [[ $start_ts -gt $end_ts ]]; then
            error_exit "起始时间不能晚于结束时间"
        fi
    fi

    # 检查输出目录是否可写
    if [[ -n "$OUTPUT_FILE" ]]; then
        local output_dir=$(dirname "$OUTPUT_FILE")
        if [[ ! -d "$output_dir" ]]; then
            error_exit "输出目录不存在: $output_dir"
        fi
        if [[ ! -w "$output_dir" ]]; then
            error_exit "输出目录无写入权限: $output_dir"
        fi
    fi
}

# =============================================================================
# 验证时间格式
# =============================================================================
validate_time_format() {
    local time_str="$1"
    
    # 尝试匹配 YYYY-MM-DD 格式
    if [[ "$time_str" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
        date -j -f "%Y-%m-%d" "$time_str" "+%Y-%m-%d" >/dev/null 2>&1 && return 0
    fi
    
    # 尝试匹配 YYYY-MM-DD HH:MM:SS 格式
    if [[ "$time_str" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}[[:space:]][0-9]{2}:[0-9]{2}:[0-9]{2}$ ]]; then
        date -j -f "%Y-%m-%d %H:%M:%S" "$time_str" "+%Y-%m-%d %H:%M:%S" >/dev/null 2>&1 && return 0
    fi
    
    return 1
}

# =============================================================================
# 从日志行提取时间戳
# =============================================================================
extract_timestamp() {
    local line="$1"
    local timestamp=""
    
    # 尝试匹配常见日志时间格式
    # 格式1: 2024-01-15 10:30:45
    if [[ "$line" =~ ([0-9]{4}-[0-9]{2}-[0-9]{2}[[:space:]][0-9]{2}:[0-9]{2}:[0-9]{2}) ]]; then
        timestamp="${BASH_REMATCH[1]}"
    # 格式2: 2024-01-15T10:30:45
    elif [[ "$line" =~ ([0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}) ]]; then
        timestamp="${BASH_REMATCH[1]}"
        timestamp="${timestamp/T/ }"
    # 格式3: 15/Jan/2024:10:30:45
    elif [[ "$line" =~ ([0-9]{2}/[A-Za-z]{3}/[0-9]{4}:[0-9]{2}:[0-9]{2}:[0-9]{2}) ]]; then
        local apache_time="${BASH_REMATCH[1]}"
        timestamp=$(date -j -f "%d/%b/%Y:%H:%M:%S" "$apache_time" "+%Y-%m-%d %H:%M:%S" 2>/dev/null || echo "")
    # 格式4: Jan 15 10:30:45 (syslog格式，需要补全年份)
    elif [[ "$line" =~ ([A-Za-z]{3}[[:space:]]+[0-9]{1,2}[[:space:]][0-9]{2}:[0-9]{2}:[0-9]{2}) ]]; then
        local syslog_time="${BASH_REMATCH[1]}"
        local current_year=$(date +%Y)
        timestamp=$(date -j -f "%b %d %H:%M:%S" "$syslog_time" "+%Y-%m-%d %H:%M:%S" 2>/dev/null || echo "")
        if [[ -n "$timestamp" ]]; then
            timestamp="${current_year}-${timestamp:5}"
        fi
    fi
    
    echo "$timestamp"
}

# =============================================================================
# 检查日志行是否在时间范围内
# =============================================================================
is_in_time_range() {
    local line="$1"
    local line_ts=$(extract_timestamp "$line")
    
    # 如果无法提取时间戳，默认包含该行
    if [[ -z "$line_ts" ]]; then
        return 0
    fi
    
    local line_epoch=$(date -j -f "%Y-%m-%d %H:%M:%S" "$line_ts" "+%s" 2>/dev/null || echo "0")
    
    if [[ -n "$START_TIME" ]]; then
        local start_epoch=$(date -j -f "%Y-%m-%d %H:%M:%S" "$START_TIME 00:00:00" "+%s" 2>/dev/null || date -j -f "%Y-%m-%d %H:%M:%S" "$START_TIME" "+%s" 2>/dev/null)
        if [[ $line_epoch -lt $start_epoch ]]; then
            return 1
        fi
    fi
    
    if [[ -n "$END_TIME" ]]; then
        local end_epoch=$(date -j -f "%Y-%m-%d %H:%M:%S" "$END_TIME 23:59:59" "+%s" 2>/dev/null || date -j -f "%Y-%m-%d %H:%M:%S" "$END_TIME" "+%s" 2>/dev/null)
        if [[ $line_epoch -gt $end_epoch ]]; then
            return 1
        fi
    fi
    
    return 0
}

# =============================================================================
# 转换为小写 (兼容 Bash 3.2)
# =============================================================================
to_lower() {
    echo "$1" | tr '[:upper:]' '[:lower:]'
}

# =============================================================================
# 检查日志行是否匹配关键词
# =============================================================================
matches_keyword() {
    local line="$1"
    
    if [[ -z "$KEYWORD" ]]; then
        return 0
    fi
    
    if $CASE_SENSITIVE; then
        [[ "$line" == *"$KEYWORD"* ]]
    else
        local line_lower=$(to_lower "$line")
        local keyword_lower=$(to_lower "$KEYWORD")
        [[ "$line_lower" == *"$keyword_lower"* ]]
    fi
}

# =============================================================================
# 判断是否为错误日志
# =============================================================================
is_error_line() {
    local line="$1"
    local line_lower=$(to_lower "$line")
    
    [[ "$line_lower" == *"error"* ]] || \
    [[ "$line_lower" == *"exception"* ]] || \
    [[ "$line_lower" == *"fatal"* ]] || \
    [[ "$line_lower" == *"critical"* ]] || \
    [[ "$line_lower" == *"失败"* ]] || \
    [[ "$line_lower" == *"错误"* ]]
}

# =============================================================================
# 处理日志文件
# =============================================================================
process_log() {
    local total_lines=0
    local matched_lines=0
    local error_lines=0
    local temp_output=$(mktemp)
    
    info "正在分析日志文件: $LOG_FILE"
    
    # 获取文件大小
    local file_size=$(du -h "$LOG_FILE" | cut -f1)
    info "文件大小: $file_size"
    
    # 读取并处理日志文件
    while IFS= read -r line || [[ -n "$line" ]]; do
        ((total_lines++))
        
        # 检查时间范围
        if ! is_in_time_range "$line"; then
            continue
        fi
        
        # 检查关键词匹配
        if ! matches_keyword "$line"; then
            continue
        fi
        
        ((matched_lines++))
        
        # 统计错误行
        if is_error_line "$line"; then
            ((error_lines++))
        fi
        
        # 保存匹配的行
        echo "$line" >> "$temp_output"
        
        # 每1000行显示进度
        if [[ $((total_lines % 1000)) -eq 0 ]]; then
            echo -ne "\r${BLUE}已处理: $total_lines 行${NC}"
        fi
    done < "$LOG_FILE"
    
    echo -e "\r${GREEN}处理完成!${NC}"
    
    # 显示统计信息
    if $SHOW_STATS; then
        echo ""
        echo "========================================"
        echo "           统计报告"
        echo "========================================"
        echo "总日志行数:    $total_lines"
        echo "匹配行数:      $matched_lines"
        echo "错误行数:      $error_lines"
        if [[ $total_lines -gt 0 ]]; then
            local match_rate=$(echo "scale=2; $matched_lines * 100 / $total_lines" | bc 2>/dev/null || echo "N/A")
            local error_rate=$(echo "scale=2; $error_lines * 100 / $total_lines" | bc 2>/dev/null || echo "N/A")
            echo "匹配率:        ${match_rate}%"
            echo "错误率:        ${error_rate}%"
        fi
        echo "========================================"
    fi
    
    # 导出结果
    if [[ -n "$OUTPUT_FILE" ]]; then
        cp "$temp_output" "$OUTPUT_FILE"
        success "结果已导出到: $OUTPUT_FILE"
    fi
    
    # 如果没有导出文件，显示匹配内容（限制前50行）
    if [[ -z "$OUTPUT_FILE" && $matched_lines -gt 0 ]]; then
        echo ""
        echo "匹配内容预览 (前50行):"
        echo "========================================"
        head -n 50 "$temp_output"
        if [[ $matched_lines -gt 50 ]]; then
            echo "... 还有 $((matched_lines - 50)) 行未显示 (使用 -o 参数导出完整结果)"
        fi
        echo "========================================"
    fi
    
    # 清理临时文件
    rm -f "$temp_output"
    
    # 返回匹配行数
    return $matched_lines
}

# =============================================================================
# 主函数
# =============================================================================
main() {
    # 解析参数
    parse_args "$@"
    
    # 校验参数
    validate_args
    
    # 处理日志
    process_log
    
    success "日志分析完成!"
}

# 执行主函数
main "$@"
