#!/bin/bash

# ============================================
# IPQ 平台 U-Boot 构建脚本
# 支持平台: ipq50xx, ipq53xx, ipq60xx, ipq807x, ipq95xx
# ============================================

# 检查是否在 GitHub Actions 环境中运行
is_github_actions() {
    if [ -n "$GITHUB_ACTIONS" ] && [ "$GITHUB_ACTIONS" = "true" ]; then
        return 0
    fi
    return 1
}

# 获取脚本所在目录的绝对路径
get_script_dir() {
    if [ -n "$GITHUB_WORKSPACE" ]; then
        echo "$GITHUB_WORKSPACE"
    else
        local script_source="${BASH_SOURCE[0]:-$0}"
        cd "$(dirname "$script_source")" && pwd
    fi
}

SCRIPT_DIR=$(get_script_dir)

# ============================================
# 平台配置
# ============================================

declare -A PLATFORM_CONFIG
declare -A PLATFORM_CONFIG_ELFBIN_VERSION

# 平台配置: [平台名]="MBN版本"
PLATFORM_CONFIG["ipq50xx"]="3"
PLATFORM_CONFIG["ipq53xx"]="6"
PLATFORM_CONFIG["ipq60xx"]="6"
PLATFORM_CONFIG["ipq807x"]="3"
PLATFORM_CONFIG["ipq95xx"]="6"

# 获取平台配置
get_platform_config() {
    local platform=$1
    local key=$2
    local config="${PLATFORM_CONFIG[$platform]}"

    if [ -z "$config" ]; then
        return 1
    fi

    IFS=':' read -r mbn_version <<< "$config"

    case "$key" in
        "mbn_version") echo "$mbn_version" ;;
        *) return 1 ;;
    esac
}

# ============================================
# 设备配置
# ============================================

# 设备配置:
# 格式: "平台:设备名:配置名:友好名"
DEVICE_LIST=(
    "ipq50xx:cmcc_mr3000d-ci:ipq5018_cmcc_mr3000d_ci:CMCC MR3000D-CI"
    "ipq50xx:cmcc_pz-l8:ipq5018_cmcc_pz_l8:CMCC PZ-L8"
    "ipq50xx:cmcc_rax3000q:ipq5018_cmcc_rax3000q:CMCC RAX3000Q(Y)"
    "ipq50xx:cucc_vs010:ipq5018_cucc_vs010:CUCC VS010"
    "ipq50xx:jdcloud_ax3000:ipq5018_jdcloud_ax3000:JDCloud AX3000"
    "ipq50xx:lingyan_lyw-30m:ipq5018_lingyan_lyw_30m:Lingyan LYW-30M / CUCC VS010 / VS010 MAX"
    "ipq50xx:tcl_t30-pro:ipq5018_tcl_t30_pro:TCL T30 Pro (CMCC)"
    "ipq50xx:xiaomi_cr8806:ipq5018_xiaomi_cr8806:Xiaomi CR8806 (CMCC)"
    "ipq50xx:ruijie_rg-ma3063:ipq5018_ruijie_rg_ma3063:Ruijie RG-MA3063 (CMCC, hw 1.00)"
    "ipq50xx:hw3000b1:ipq5018_hw3000b1:HW3000B1"
    "ipq50xx:tplink_wma302:ipq5018_tplink_wma302:TP-Link WMA302"
    "ipq50xx:tplink_wma302_ram:ipq5018_tplink_wma302_ram:TP-Link WMA302 (RAM rescue)"
    "ipq50xx:tplink_wta301:ipq5018_tplink_wta301:TP-Link WTA301"
    "ipq50xx:tplink_wta301_ram:ipq5018_tplink_wta301_ram:TP-Link WTA301 (RAM rescue)"
    "ipq53xx:jdcloud_re-cs-06:ipq5332_jdcloud_re_cs_06:JDCloud BE6500"
    "ipq53xx:jdcloud_re-cs-08:ipq5332_jdcloud_re_cs_08:JDCloud ER2"
    "ipq53xx:xiaomi_be3600-pro:ipq5332_xiaomi_be3600_pro:Xiaomi BE3600 Pro (5/8 Ethernet ports)"
    "ipq60xx:anysafe_e1:ipq6018_anysafe_e1:AnySafe E1"
    "ipq60xx:cmiot_ax18:ipq6018_cmiot_ax18:CMIOT AX18"
    "ipq60xx:glinet_gl-ax1800:ipq6018_glinet_gl_ax1800:GL.iNet AX1800"
    "ipq60xx:jdcloud_re-cs-02:ipq6018_jdcloud_re_cs_02:JDCloud AX6600 (Athena)"
    "ipq60xx:jdcloud_re-cs-07:ipq6018_jdcloud_re_cs_07:JDCloud ER1"
    "ipq60xx:jdcloud_re-ss-01:ipq6018_jdcloud_re_ss_01:JDCloud AX1800 Pro (Arthur)"
    "ipq60xx:link_nn6000:ipq6018_link_nn6000:Link NN6000"
    "ipq60xx:oceanblue_s200-h:ipq6018_oceanblue_s200_h:OceanBlue Cloud S200-H"
    "ipq60xx:philips_ly1800:ipq6018_philips_ly1800:Philips LY1800"
    "ipq60xx:qihoo_360v6:ipq6018_qihoo_360v6:Qihoo 360V6"
    "ipq60xx:redmi_ax5:ipq6018_redmi_ax5:Redmi AX5"
    "ipq60xx:redmi_ax5-jdcloud:ipq6018_redmi_ax5_jdcloud:Redmi AX5 JDCloud"
    "ipq60xx:sy_y6010:ipq6018_sy_y6010:SY Y6010"
    "ipq60xx:xiaomi_ax1800:ipq6018_xiaomi_ax1800:Xiaomi AX1800"
    "ipq60xx:zn_m2:ipq6018_zn_m2:ZN M2"
    "ipq807x:aliyun_ap8220:ipq807x_aliyun_ap8220:Aliyun AP8220"
    "ipq807x:cradlepoint_e320:ipq807x_cradlepoint_e320:Cradlepoint E320"
    "ipq807x:inseego_fg2000:ipq807x_inseego_fg2000:Inseego FG2000"
    "ipq807x:oppo_ckb01:ipq807x_oppo_ckb01:OPPO CKB01 (SoftBank Air 5G)"
    "ipq807x:redmi_ax6:ipq807x_redmi_ax6:Redmi AX6"
    "ipq807x:xiaomi_ax3600:ipq807x_xiaomi_ax3600:Xiaomi AX3600"
    "ipq807x:xiaomi_ax9000:ipq807x_xiaomi_ax9000:Xiaomi AX9000"
)

# 获取设备配置
get_device_config() {
    local device_name=$1
    local key=$2

    for device in "${DEVICE_LIST[@]}"; do
        IFS=':' read -r platform dev_name config_name friendly_name <<< "$device"
        if [ "$dev_name" = "$device_name" ]; then
            case "$key" in
                "platform") echo "$platform" ;;
                "config_name") echo "$config_name" ;;
                "friendly_name") echo "$friendly_name" ;;
                "all") echo "$platform:$dev_name:$config_name:$friendly_name" ;;
                *) return 1 ;;
            esac
            return 0
        fi
    done
    return 1
}

# 获取平台下的所有设备
get_devices_by_platform() {
    local platform=$1
    local result=()

    for device in "${DEVICE_LIST[@]}"; do
        IFS=':' read -r dev_platform dev_name config_name friendly_name <<< "$device"
        if [ "$dev_platform" = "$platform" ]; then
            result+=("$dev_name")
        fi
    done

    echo "${result[@]}"
}

# 获取所有设备名
get_all_devices() {
    local result=()

    for device in "${DEVICE_LIST[@]}"; do
        IFS=':' read -r platform dev_name config_name friendly_name <<< "$device"
        result+=("$dev_name")
    done

    echo "${result[@]}"
}

# ============================================
# Git 版本信息
# ============================================

get_git_version() {
    local srctree="${SCRIPT_DIR}/u-boot-2016"
    local git_hash="unknown"
    local git_dirty="0"

    # 获取 Git Hash
    for try in . .. ../..; do
        if git_hash=$(git -C "$srctree/$try" rev-parse --short=7 HEAD 2>/dev/null); then
            break
        fi
    done

    # 获取 Dirty 状态
    for try in . .. ../..; do
        if git -C "$srctree/$try" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
            if [ -n "$(git -C "$srctree/$try" status --porcelain --untracked-files=no 2>/dev/null)" ]; then
                git_dirty="1"
            else
                git_dirty="0"
            fi
            break
        fi
    done

    local dirty_flag=""
    if [ "$git_dirty" = "1" ]; then
        dirty_flag="-dirty"
    fi

    echo "${git_hash}${dirty_flag}"
}

# ============================================
# 日志系统
# ============================================

LOG_FILE=""
BUILD_RESULTS=()

# 初始化日志
#
# v16 修正：原来 compile_device 里把 LOG_FILE 重新拼成
#   bin/${uboot_version}/log-${uboot_version}.txt   （261214_135454_47eef64）
# 而 build_targets 建出来的目录是
#   bin/${release_version}/                         （26.12.14-13.54.54-47eef64）
# 两者不是同一个目录，于是每一次 log_message 都报
#   ./build.sh: line 221: .../bin/261214_.../log-....txt: No such file or directory
# 配置其实已经写成功了（"configuration written to .config"），却被这条写日志的
# 失败带偏，走到"错误: 配置失败"——CI 上就是这么挂的（2026-12-14 13:54 日志）。
# 现在：路径只由 init_logging 决定，compile_device 不再覆盖；并且所有写日志的
# 函数都先确保目录存在，任何一处漏建目录都不会再污染构建结果。
ensure_log_dir() {
    [ -n "$LOG_FILE" ] || return 1
    local dir
    dir=$(dirname "$LOG_FILE")
    [ -d "$dir" ] || mkdir -p "$dir" 2>/dev/null
    return 0
}

init_logging() {
    local log_dir=$1
    local release_version=$2

    if [ ! -d "$log_dir" ]; then
        mkdir -p "$log_dir"
    fi

    LOG_FILE="${log_dir}/log-${release_version}.txt"

    echo "==========================================" > "$LOG_FILE"
    echo "编译开始时间: $(TZ=UTC-8 date '+%Y-%m-%d %H:%M:%S')" >> "$LOG_FILE"
    echo "==========================================" >> "$LOG_FILE"
}

# 日志输出函数（带时间戳）
log_message() {
    local message="$*"
    local timestamp=$(TZ=UTC-8 date '+%Y-%m-%d %H:%M:%S')

    echo "$message"

    if ensure_log_dir; then
        echo "[$timestamp] $message" >> "$LOG_FILE"
    fi
}

# 日志 echo 函数（不带时间戳）
log_echo() {
    local message="$*"

    echo "$message"

    if ensure_log_dir; then
        echo "$message" >> "$LOG_FILE"
    fi
}

# 日志 printf 函数（不带时间戳）
log_printf() {
    if [ $# -eq 0 ]; then
        return
    fi

    printf "$@"

    if ensure_log_dir; then
        printf "$@" >> "$LOG_FILE"
    fi
}

# ============================================
# 编译环境设置
# ============================================

setup_build_env() {
    log_message "设置编译环境"

    export ARCH=arm
    export CROSS_COMPILE=arm-openwrt-linux-
    export TARGETCC="${CROSS_COMPILE}gcc"
    export STAGING_DIR="${SCRIPT_DIR}/staging_dir"
    export HOSTLDFLAGS="-L${STAGING_DIR}/usr/lib -znow -zrelro -pie"
    export PATH="${STAGING_DIR}/toolchain-arm_cortex-a7_gcc-5.2.0_musl-1.1.16_eabi/bin:$PATH"

    # ------------------------------------------------------------------
    # 关键：清掉外部环境里可能残留的 HOSTCFLAGS / KCFLAGS / CFLAGS。
    #
    # 本仓库 Makefile 用的是赋值（不是追加）：
    #   HOSTCFLAGS = -Wall -Wstrict-prototypes -O2 -fomit-frame-pointer
    #   KBUILD_CFLAGS := -Wall ... -Werror
    # 但环境变量对 make 来说是"命令行级"的，优先级高于 Makefile 里的赋值。
    # 一旦外层（CI runner / 用户 shell / .bashrc）导出过 HOSTCFLAGS 或 CFLAGS，
    # 就会把 -Werror 之类的开关一路灌进宿主编译（HOSTCC 编 scripts/kconfig/conf），
    # 表现为 defconfig 阶段报 warning、随后被判失败（CI 2026-12-14 13:54 现场
    # 就是 confdata.c 的 -Wdiscarded-qualifiers）。
    # 这里统一 unset，让 Makefile 用自己的一套；交叉编译的告警降级另外用
    # KCFLAGS 在 make 命令行上给（命令行变量优先级最高，且不影响 HOSTCC）。
    # ------------------------------------------------------------------
    unset HOSTCFLAGS HOSTCXXFLAGS CFLAGS CXXFLAGS CPPFLAGS LDFLAGS KCFLAGS AFLAGS 2>/dev/null

    return 0
}

# 设置编译环境（供外部 source 使用）
setup_env() {
    if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
        echo "要在当前 shell 中设置编译环境，请执行: source ${BASH_SOURCE[0]} setup_env"
        return 1
    fi

    setup_build_env

    echo ""
    echo "ARCH=$ARCH"
    echo "CROSS_COMPILE=$CROSS_COMPILE"
    echo "TARGETCC=$TARGETCC"
    echo "STAGING_DIR=$STAGING_DIR"
    echo "HOSTLDFLAGS=$HOSTLDFLAGS"
    echo ""
    echo "编译环境设置完成"

    return 0
}

# ============================================
# 缓存清理
# ============================================

# 清理编译缓存
clean_cache() {
    cd "${SCRIPT_DIR}/u-boot-2016/" || return 1

    # TODO: 参考 .gitignore 更新清理规则
    # 清理编译产物
    find . -type f \
        \( \
            -name '.*.cmd' -o \
            -name '.*.tmp' -o \
            -name '*.o' -o \
            -name '*.o.*' -o \
            -name '*.a' -o \
            -name '*.s' -o \
            -name '*.su' -o \
            -name '*.mod.c' -o \
            -name '*.i' -o \
            -name '*.lst' -o \
            -name '*.order' -o \
            -name '*.elf' -o \
            -name '*.swp' -o \
            -name '*.bin' -o \
            -name '*.patch' -o \
            -name '*.cfgtmp' -o \
            -name '*.exe' -o \
            -name 'MLO*' -o \
            -name 'SPL' -o \
            -name 'System.map' -o \
            -name 'LOG' -o \
            -name '*.orig' -o \
            -name '*~' -o \
            -name '#*#' -o \
            -name 'cscope.*' -o \
            -name 'tags' -o \
            -name 'ctags' -o \
            -name 'etags' -o \
            -name 'GPATH' -o \
            -name 'GRTAGS' -o \
            -name 'GSYMS' -o \
            -name 'GTAGS' \
        \) -delete 2>/dev/null

    rm -rf \
        .config \
        .gdb_history \
        .stgit-edit.txt \
        .u-boot* \
        arch/arm/dts/dtbtable.S \
        dtb_combined* \
        include/config \
        include/generated \
        scripts/kconfig/conf \
        scripts/basic/fixdep \
        tools/gen_eth_addr \
        tools/img2srec \
        tools/proftool \
        tools/fdtgrep \
        tools/envcrc \
        tools/dumpimage \
        u-boot* 2>/dev/null

    return 0
}

# ============================================
# 依赖管理
# ============================================

# 检查编译依赖
check_dependencies() {
    local missing_deps=0
    local optional_missing=0

    setup_build_env

    echo "检查编译依赖"

    # 必需的系统工具
    local required_tools=(
        "make"
        "gcc"
        "g++"
        "arm-openwrt-linux-gcc"
        "arm-openwrt-linux-strip"
        "dtc"
        "python3"
        "perl"
        "truncate"
        "stat"
        "find"
        "rm"
        "mkdir"
        "cp"
        "mv"
        "zip"
        "tar"
    )

    # 可选工具（用于网页文件压缩）
    local optional_tools=(
        "html-minifier-terser"
        "cleancss"
        "terser"
    )

    # Perl 模块依赖
    local perl_modules=(
        "IO::Compress::Gzip"
    )

    # 获取工具版本号的函数
    get_version() {
        local tool=$1
        local version=""

        case $tool in
            "make")
                version=$(make --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                ;;
            "gcc")
                version=$(gcc --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                ;;
            "g++")
                version=$(g++ --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                ;;
            "arm-openwrt-linux-gcc")
                version=$($tool --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                [ -z "$version" ] && version=$($tool -dumpversion 2>/dev/null)
                ;;
            "arm-openwrt-linux-strip")
                version=$($tool --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                ;;
            "dtc")
                version=$(dtc --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                ;;
            "python3")
                version=$(python3 --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                ;;
            "perl")
                version=$(perl --version 2>/dev/null | grep -oE 'v[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1 | sed 's/v//')
                ;;
            "truncate")
                version=$(truncate --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                [ -z "$version" ] && version=$(coreutils --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                ;;
            "stat")
                version=$(stat --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                [ -z "$version" ] && version=$(coreutils --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                ;;
            "find")
                version=$(find --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                [ -z "$version" ] && version=$(findutils --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                ;;
            "rm"|"mkdir"|"cp"|"mv")
                version=$($tool --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                [ -z "$version" ] && version=$(coreutils --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                ;;
            "zip")
                version=$(zip --version 2>/dev/null | head -n2 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                ;;
            "tar")
                version=$(tar --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                ;;
            "html-minifier-terser")
                version=$(html-minifier-terser --version 2>/dev/null)
                ;;
            "cleancss")
                version=$(cleancss --version 2>/dev/null)
                ;;
            "terser")
                version=$(terser --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
                ;;
            *)
                version=""
                ;;
        esac

        if [ -n "$version" ]; then
            echo "$version"
        else
            echo "未知版本"
        fi
    }

    # 检查必需工具
    echo "检查必需工具:"
    for tool in "${required_tools[@]}"; do
        if command -v "$tool" >/dev/null 2>&1; then
            local version=$(get_version "$tool")
            echo "  ✓ $tool (版本: $version)"
        else
            echo "  ✗ $tool (缺失)"
            missing_deps=$((missing_deps + 1))
        fi
    done

    # 检查可选工具
    echo -e "\n检查可选工具（用于网页文件压缩）:"
    for tool in "${optional_tools[@]}"; do
        if command -v "$tool" >/dev/null 2>&1; then
            local version=$(get_version "$tool")
            echo "  ✓ $tool (版本: $version)"
        else
            echo "  ✗ $tool (缺失 - 可选)"
            optional_missing=$((optional_missing + 1))
        fi
    done

    # 检查 Perl 模块
    echo -e "\n检查 Perl 模块:"
    for module in "${perl_modules[@]}"; do
        if perl -M"$module" -e "1" 2>/dev/null; then
            local version=$(perl -M"$module" -e "print \$${module}::VERSION" 2>/dev/null)
            if [ -n "$version" ]; then
                echo "  ✓ $module (版本: $version)"
            else
                echo "  ✓ $module (版本未知)"
            fi
        else
            echo "  ✗ $module (缺失)"
            missing_deps=$((missing_deps + 1))
        fi
    done

    # 检查 Python3 模块
    echo -e "\n检查 Python3 模块:"
    if command -v python3 >/dev/null 2>&1; then
        local py_version=$(python3 --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)
        echo "  ✓ Python3 (版本: $py_version)"

        local py_modules=("os" "sys" "struct")
        for py_mod in "${py_modules[@]}"; do
            if python3 -c "import $py_mod" 2>/dev/null; then
                echo "    ✓ $py_mod"
            else
                echo "    ✗ $py_mod (缺失)"
                missing_deps=$((missing_deps + 1))
            fi
        done
    else
        echo "  ✗ Python3 (无法运行)"
        missing_deps=$((missing_deps + 1))
    fi

    # 输出总结
    echo -e "\n=== 依赖检查总结 ==="
    if [ $missing_deps -eq 0 ]; then
        echo "所有必需依赖已满足 ✓"
        if [ $optional_missing -gt 0 ]; then
            echo "注意: 有 $optional_missing 个可选工具未安装"
            echo "      这将影响网页文件的压缩效果"
        fi
        return 0
    else
        echo "错误: 缺少 $missing_deps 个必需依赖 ✗"
        echo "请运行 'sudo ./build.sh install_deps' 安装缺失的依赖"
        return 1
    fi
}

# 安装编译依赖
install_dependencies() {
    # 检查是否以 root 权限运行
    if [ "$EUID" -ne 0 ]; then
        echo "错误: 安装依赖需要 root 权限"
        echo "请使用 sudo 运行此命令:"
        echo "  sudo ${BASH_SOURCE[0]} install_deps"
        return 1
    fi

    setup_build_env

    echo "开始安装编译依赖"

    # 检测包管理器
    local pkg_manager=""
    local install_cmd=""
    local update_cmd=""

    if command -v apt >/dev/null 2>&1; then
        pkg_manager="apt"
        install_cmd="apt install -y"
        update_cmd="apt update"
    elif command -v yum >/dev/null 2>&1; then
        pkg_manager="yum"
        install_cmd="yum install -y"
        update_cmd="yum check-update"
    elif command -v dnf >/dev/null 2>&1; then
        pkg_manager="dnf"
        install_cmd="dnf install -y"
        update_cmd="dnf check-update"
    elif command -v pacman >/dev/null 2>&1; then
        pkg_manager="pacman"
        install_cmd="pacman -S --noconfirm"
        update_cmd="pacman -Sy"
    elif command -v apk >/dev/null 2>&1; then
        pkg_manager="apk"
        install_cmd="apk add"
        update_cmd="apk update"
    else
        echo "错误: 未找到支持的包管理器 (apt, yum, dnf, pacman, apk)"
        return 1
    fi

    echo "检测到包管理器: $pkg_manager"

    # 更新包索引
    echo "更新包索引"
    eval "$update_cmd"

    # 安装基础开发工具
    echo "安装基础开发工具"
    case $pkg_manager in
        apt)
            $install_cmd build-essential
            $install_cmd device-tree-compiler
            $install_cmd python3
            $install_cmd perl
            $install_cmd coreutils
            $install_cmd nodejs npm
            $install_cmd git
            $install_cmd zip
            $install_cmd tar
            ;;
        yum|dnf)
            $install_cmd gcc gcc-c++ make
            $install_cmd dtc
            $install_cmd python3
            $install_cmd perl
            $install_cmd coreutils
            $install_cmd nodejs npm
            $install_cmd git
            $install_cmd zip
            $install_cmd tar
            ;;
        pacman)
            $install_cmd base-devel
            $install_cmd dtc
            $install_cmd python
            $install_cmd perl
            $install_cmd coreutils
            $install_cmd nodejs npm
            $install_cmd git
            $install_cmd zip
            $install_cmd tar
            ;;
        apk)
            $install_cmd build-base
            $install_cmd dtc
            $install_cmd python3
            $install_cmd perl
            $install_cmd coreutils
            $install_cmd nodejs npm
            $install_cmd git
            $install_cmd zip
            $install_cmd tar
            ;;
    esac

    # 安装 Perl 模块
    echo "安装 Perl 模块"
    if command -v cpan >/dev/null 2>&1; then
        # 尝试使用包管理器安装 Perl 模块
        case $pkg_manager in
            apt)
                $install_cmd libio-compress-perl
                ;;
            yum|dnf)
                $install_cmd perl-IO-Compress
                ;;
            pacman)
                $install_cmd perl-io-compress
                ;;
            apk)
                $install_cmd perl-io-compress
                ;;
        esac

        # 如果包管理器安装失败，使用 cpan
        if ! perl -MIO::Compress::Gzip -e 1 2>/dev/null; then
            echo "尝试使用 cpan 安装 IO::Compress::Gzip"
            cpan -i IO::Compress::Gzip
        fi
    else
        echo "警告: cpan 未安装，无法自动安装 Perl 模块"
        echo "请手动安装 Perl 模块 IO::Compress::Gzip"
    fi

    # 安装 Node.js 工具（用于网页文件压缩）
    echo "安装 Node.js 工具（用于网页文件压缩）"
    if command -v npm >/dev/null 2>&1; then
        echo "安装 html-minifier-terser"
        npm install -g html-minifier-terser

        echo "安装 clean-css-cli"
        npm install -g clean-css-cli

        echo "安装 terser"
        npm install -g terser
    else
        echo "警告: npm 未安装，无法安装 Node.js 工具"
        echo "如需网页文件压缩功能，请手动安装:"
        echo "  npm install -g html-minifier-terser clean-css-cli terser"
    fi

    # 检查工具链
    echo -e "\n检查工具链"
    local toolchains=(
        "arm-openwrt-linux-gcc"
        "arm-openwrt-linux-strip"
    )

    local missing_toolchain=0
    for tool in "${toolchains[@]}"; do
        if ! command -v "$tool" >/dev/null 2>&1; then
            echo "  注意: 未找到 $tool"
            missing_toolchain=$((missing_toolchain + 1))
        fi
    done

    if [ $missing_toolchain -gt 0 ]; then
        echo -e "\n注意: 部分工具链未找到"
        echo "请确保工具链已安装并在 PATH 环境变量中"
        echo "工具链通常位于:"
        echo "  ${SCRIPT_DIR}/staging_dir/toolchain-arm_cortex-a7_gcc-5.2.0_musl-1.1.16_eabi/bin/"
    fi

    echo -e "\n依赖安装完成！"
    echo "建议运行 '${BASH_SOURCE[0]} check_deps' 验证安装结果"
}

# ============================================
# 文件填充
# ============================================

# 获取目标文件大小（U-Boot 文件将被填充到此大小）
get_target_file_size() {
    local device_name=$1

    # TODO: 根据不同设备设置目标大小（从 DEVICE_LIST 中获取目标大小）
    # 目前暂时统一使用 640 KiB
    case "$device_name" in
        tplink_wma302)
            # 主产物写 0:APPSBL（0x2A0000），分区 0x80000。
            target_size=524288
            ;;
        tplink_wta301)
            # 同 WMA302：主产物写 0:APPSBL，分区 0x80000。
            target_size=524288
            ;;
        tplink_wma302_ram|tplink_wta301_ram)
            # RAM 试跑版就是原始 ELF，不填充（0 表示跳过填充）
            target_size=0
            ;;
        *)
            target_size=655360
            ;;
    esac

    echo "$target_size"
}

# ============================================
# 核心编译函数
# ============================================

compile_device() {
    local dev_name=$1
    local uboot_version=$2
    local output_dir=$3

    # 获取设备配置
    local device_config=$(get_device_config "$dev_name" "all")
    if [ -z "$device_config" ]; then
        log_message "错误: 未知设备 '$dev_name'"
        return 1
    fi

    IFS=':' read -r platform device_name config_name friendly_name <<< "$device_config"

    log_message "=========================================="
    log_message "开始编译: $friendly_name ($device_name)"
    log_message "目标平台: $platform"
    log_message "=========================================="

    # 设置编译环境
    setup_build_env

    # 清理编译缓存
    log_message "清理编译缓存"
    clean_cache

    # 进入编译目录
    cd "${SCRIPT_DIR}/u-boot-2016/" || {
        log_message "错误: 无法进入编译目录: ${SCRIPT_DIR}/u-boot-2016/"
        return 1
    }
    # 日志路径沿用 init_logging 的结果（bin/${release_version}/log-*.txt）。
    # 这里绝对不能再拿 $uboot_version 重新拼一遍：那是 261214_135454_47eef64
    # 形式的目录名，跟 release_version（26.12.14-13.54.54-47eef64）不是同一个
    # 目录，会把每条日志都变成 "No such file or directory"（CI 2026-12-14 挂在这）。
    # 只在真的没初始化过的时候兜底，防止直接调 compile_device 的场景。
    if [ -z "$LOG_FILE" ]; then
        LOG_FILE="${SCRIPT_DIR}/bin/${uboot_version}/log-${uboot_version}.txt"
        mkdir -p "$(dirname "$LOG_FILE")"
    fi

    # make 的退出码要穿透 tee：不开 pipefail 时 `make | tee` 永远返回 0，
    # 编译失败也会继续走 Strip/MBN（已踩坑：make Error 2 后仍执行了 strip）。
    set -o pipefail

    # 配置
    #
    # v16：defconfig 这一步只看 make 自己的退出码，输出重定向到临时文件后再
    # 挑关键行写进日志。原来 `make ... | tee -a "$LOG_FILE"` 有两个坑：
    #   1) 一旦日志路径有问题，tee 先失败，退出码非 0 → 明明 "configuration
    #      written to .config" 成功了，也会报"错误: 配置失败"（CI 13:54 现场）；
    #   2) kconfig 编译过程有 warning，混在日志里不好排查。
    log_message "构建配置: ${config_name}_defconfig"
    local cfg_log
    cfg_log=$(mktemp /tmp/uboot-cfg.XXXXXX 2>/dev/null || echo "/tmp/uboot-cfg.$$")
    if make ${config_name}_defconfig > "$cfg_log" 2>&1; then
        log_message "  配置写入 .config 成功"
        if grep -q 'warning:' "$cfg_log"; then
            log_message "  （配置阶段有 $(grep -c 'warning:' "$cfg_log") 条 warning，已忽略）"
        fi
    else
        log_message "错误: 配置失败"
        # 把 kconfig 的报错原样抄进日志，便于定位
        while IFS= read -r line; do
            log_message "  $line"
        done < <(grep -iE 'error|undefined|No rule|停止|cannot' "$cfg_log" | head -n 30)
        rm -f "$cfg_log"
        cd "$SCRIPT_DIR"
        return 1
    fi
    rm -f "$cfg_log"

    # ------------------------------------------------------------------
    # 配置结果抽检（v17 新增）。
    #
    # 背景：踩过一次"zip 更新了、仓库里还是旧 defconfig"——两次 CI 日志
    # 逐字节一致，只能靠产物差异倒推。这里把关键符号直接打进日志，
    # WMA302 两个目标再做硬校验，旧 defconfig 一进来立刻报错退出，
    # 不用等到 4 分钟编译完再在链接阶段炸 undefined reference。
    # ------------------------------------------------------------------
    log_message "  .config 抽检:"
    # WMA302 / WTA301 共用同一套 TP-Link 舞台（0:APPSBL + RAM 试跑），
    # 这里把各自的符号抽出来，下面的硬校验按板子取。
    local tplink_target="" tplink_env=""
    case "$device_name" in
        tplink_wma302|tplink_wma302_ram)
            tplink_target=CONFIG_TARGET_IPQ5018_TPLINK_WMA302
            tplink_env=CONFIG_WMA302_ENV_NOWHERE
            ;;
        tplink_wta301|tplink_wta301_ram)
            tplink_target=CONFIG_TARGET_IPQ5018_TPLINK_WTA301
            tplink_env=CONFIG_WTA301_ENV_IN_TRAINING_TAIL
            ;;
    esac
    local key val
    for key in CONFIG_TARGET_IPQ5018_TPLINK_WMA302 CONFIG_WMA302_ENV_NOWHERE \
               CONFIG_TARGET_IPQ5018_TPLINK_WTA301 CONFIG_WTA301_ENV_IN_TRAINING_TAIL \
               CONFIG_MMC_FLASH CONFIG_ENV_IS_NOWHERE CONFIG_ENV_IS_IN_NAND \
               CONFIG_ENV_IS_IN_MMC CONFIG_MMC; do
        val="(未定义)"
        grep -q "^${key}=y$" .config && val="y"
        grep -q "^# ${key} is not set$" .config && val="n"
        log_message "    ${key}=${val}"
    done
    if [ -n "$tplink_target" ]; then
        if ! grep -q "^${tplink_target}=y$" .config; then
            log_message "错误: .config 里没有 ${tplink_target}=y —— overlay 的 defconfig 没生效，检查仓库 u-boot-2016/configs/ 里是不是旧文件"
            cd "$SCRIPT_DIR"
            return 1
        fi
        if ! grep -q "^${tplink_env}=y$" .config; then
            log_message "错误: .config 里没有 ${tplink_env}=y —— 旧 defconfig（env 查询会复位）"
            cd "$SCRIPT_DIR"
            return 1
        fi
        # MMC_FLASH 必须为 y：failsafe/、lib/flashrw.c、lib/ipq_api.c、
        # lib/bootconfig.c、common/cmd_flashrw.c 全都无条件调用 mmc_get_dev()/
        # find_mmc_device()/mmc_host/get_partition_info_efi*()，
        # CONFIG_EFI_PARTITION 也是跟着这段一起定义的。关掉 MMC 会一次炸出
        # 十几个 undefined reference（CI 17:23 现场）。
        # board_mmc_env_init 由 board_init.c 里的桩提供（见踩坑 #13）。
        if ! grep -q "^CONFIG_MMC_FLASH=y$" .config; then
            log_message "错误: .config 里 CONFIG_MMC_FLASH 不是 y —— failsafe/flashrw/ipq_api 无条件依赖 MMC API，会炸一串 undefined reference"
            cd "$SCRIPT_DIR"
            return 1
        fi
    fi

    # 编译
    log_message "开始编译"
    # 注意：编译输出一律不带 -Werror 开关。本仓库 KBUILD_CFLAGS 里写死了
    # -Werror，板级代码里任何一处 unused/未初始化告警都会把整个目标打死
    # （WMA302 踩过两次）。这里用两个通道把告警降级：
    #   KCFLAGS      —— 只作用于目标（arm）代码，进 KBUILD_CFLAGS 末尾，
    #                   后写的 -Wno-error 覆盖前面的 -Werror；
    #   EXTRA_CFLAGS —— kbuild 的 per-directory 兼容通道，多一层保险。
    # 两者都不影响 HOSTCC（宿主编译 scripts/kconfig 等工具），所以不会把
    # -Wno-error 泄漏到 host 工具上。
    local make_exit=0
    make V=s KCFLAGS="-Wno-error" EXTRA_CFLAGS="-Wno-error" 2>&1 | tee -a "$LOG_FILE" || make_exit=$?

    if [ $make_exit -ne 0 ]; then
        log_message "错误: 编译失败 (退出码: $make_exit)"
        # 把最后几行 error 抄进日志摘要，避免 CI 上还要翻全量日志
        grep -iE 'error:|Error [0-9]' "$LOG_FILE" 2>/dev/null | tail -n 15 | while IFS= read -r l; do
            log_message "  $l"
        done
        cd "$SCRIPT_DIR"
        return 1
    fi

    # 产物兜底：make 成功但没有 u-boot.bin（个别 defconfig 的 OBJCOPY 规则
    # 依赖 BUILD_ROM/ELF_FINALIZE），用交叉 objcopy 自己转一份，避免后面
    # 的打包分支因为"缺少 u-boot.bin"整台失败。
    if [ ! -f "./u-boot.bin" ] && [ -f "./u-boot" ]; then
        if ${CROSS_COMPILE}objcopy -O binary ./u-boot ./u-boot.bin 2>>"$LOG_FILE"; then
            log_message "补生成 u-boot.bin（objcopy）"
        else
            log_message "警告: objcopy 生成 u-boot.bin 失败"
        fi
    fi

    # Boards built from public sources only get "-untested" in the file name.
    local untested_suffix=""
    grep -q '^CONFIG_BOARD_UNTESTED=y' .config && untested_suffix="-untested"
    local base_name="uboot-${platform}-${device_name}${untested_suffix}-${uboot_version}"
    local output_file="${output_dir}/${base_name}.bin"

    # ------------------------------------------------------------------
    # TP-Link WMA302：0:APPSBL 吃标准 ELF32（入口 0x4A920000），不需要 MBN。
    #
    # 产物（一次构建全给）：
    #   .bin         524288 B -> 刷 0:APPSBL @ 0x2A0000（主产物，命名同其它机型）
    #   .ram.elf     链 0x49900000 的 ET_EXEC -> tftpboot + bootelf 内存试跑
    #   .elf         原始 ELF（链 0x4A920000），备查
    #   .u-boot.bin  objcopy 产物，备查
    #
    # v15 修正：RAM 版原来在主产物之后"换 defconfig 再编一次"，会覆盖掉
    # 已经拷进 output_dir 的 .elf/.u-boot.bin，而且 make 失败就被静默跳过
    # —— 表现为"构建成功但没有文件"。现在改成先编 RAM 版、把它拷出去，
    # 再切回 APPSBL defconfig 编主产物；RAM 版失败只告警，主产物照出。
    # ------------------------------------------------------------------
    if [ "$device_name" = "tplink_wma302" ] || [ "$device_name" = "tplink_wma302_ram" ] || \
       [ "$device_name" = "tplink_wta301" ] || [ "$device_name" = "tplink_wta301_ram" ]; then
        # 两块 TP-Link 板共用这套打包：只是 defconfig 前缀和镜像说明不同。
        local tplink_cfg="ipq5018_tplink_wma302"
        local tplink_label="WMA302"
        local tplink_ram_target="tplink_wma302_ram"
        case "$device_name" in
            tplink_wta301|tplink_wta301_ram)
                tplink_cfg="ipq5018_tplink_wta301"
                tplink_label="WTA301"
                tplink_ram_target="tplink_wta301_ram"
                ;;
        esac
        log_message "${tplink_label} overlay v16：.bin(0x4A920000) + .ram.elf(0x49900000, ET_EXEC, ENV_NOWHERE)"

        # ------------------------------------------------------------------
        # 打点自检：确认 overlay 真的覆盖到仓库里了。
        #
        # 上板时如果连 'W'/'D' 都看不到，只有两种可能：段没装对，或者
        # 代码压根没编进去。后者最容易被忽略 —— arch/arm/lib/crt0.S 是
        # 新增文件，`git add -u` / `git commit -am` 都不会带上它，
        # 于是 CI 构建出的镜像和上一版一字节不差（实测 514300 B 两次相同）。
        # 这里把结论直接写进日志，省得靠 ELF 大小反推。
        # ------------------------------------------------------------------
        local probe_ok=0
        grep -q "0x078AF000" arch/arm/lib/crt0.S 2>/dev/null && probe_ok=$((probe_ok + 1))
        grep -q "0x078AF000" board/qca/arm/common/board_init.c 2>/dev/null && probe_ok=$((probe_ok + 1))
        if [ "$probe_ok" = "2" ]; then
            log_message "  早期打点: crt0('W') + dram_init('D') 均已就位"
        else
            log_message "  警告: 早期打点只找到 ${probe_ok}/2 —— overlay 没覆盖全！"
            log_message "        arch/arm/lib/crt0.S 是新增文件，git add -u 不会带上它"
        fi

        # ------------------------------------------------------------------
        # 槽镜像打包（内嵌实现，不依赖仓库根目录的 pack_slot.py）
        #   $1 槽大小（0 = 只校验不填充）  $2 elf|lzma|raw  $3 输入  $4 输出
        #   $5 期望入口（默认 0x4A920000；RAM 版传 0x49900000）
        #
        # elf ：APPSBL 格式 —— 原厂 0:APPSBL 就是标准 ELF32，入口 0x4A920000，
        #       尾部补 0x00 到槽大小。SBL 自己解析 program header 装段。
        # lzma：normal_boot 格式（链 0x49900000 的另一套镜像才用得上）
        # raw ：裸二进制，仅作参考
        # ------------------------------------------------------------------
        wma302_pack() {
            python3 -B - "$1" "$2" "$3" "$4" "${5:-}" "${6:-}" <<'PYEOF_PACK'
import lzma, os, struct, sys

slot, mode, src, dst = int(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4]
want_entry = int(sys.argv[5], 0) if len(sys.argv) > 5 and sys.argv[5] else 0x4A920000
want_exec = len(sys.argv) > 6 and sys.argv[6] == "exec"
raw = open(src, "rb").read()
print("输入 %s  %d B  槽 %d B  模式 %s" % (src, len(raw), slot, mode))

if mode == "elf":
    if raw[:4] != b"\x7fELF":
        print("!! 输入不是 ELF（头 %s）" % raw[:4].hex())
        sys.exit(1)
    if raw[4] != 1 or raw[5] != 1:
        print("!! 不是 ELF32 小端（class=%d data=%d）" % (raw[4], raw[5]))
        sys.exit(1)
    entry = struct.unpack_from("<I", raw, 24)[0]
    phoff = struct.unpack_from("<I", raw, 28)[0]
    phentsize = struct.unpack_from("<H", raw, 42)[0]
    phnum = struct.unpack_from("<H", raw, 44)[0]
    if want_exec:
        # bootelf 的 valid_elf_image() 有硬性判断：
        #   if (ehdr->e_type != ET_EXEC) { 报错 return 0; }
        # 而本仓库用 PIE 链接（arch/arm/config.mk: LDFLAGS_u-boot += -pie ...），
        # 产出的是 ET_DYN(3)。改这一个字段，节表/段表/入口都不动。
        buf = bytearray(raw)
        old_type = struct.unpack_from("<H", buf, 16)[0]
        struct.pack_into("<H", buf, 16, 2)      # ET_EXEC
        print("e_type      0x%X -> 0x2（ET_EXEC，bootelf 只认这个）" % old_type)

        # 更要紧的一条：bootelf 装段用的是 p_paddr，不是 p_vaddr！
        #   cmd_elf.c: addr = (void *)phdr->p_paddr;
        #              memcpy(addr, ...);
        # -pie 链接出来的 ET_DYN，p_paddr 经常是 0（PIE 的"物理地址"无意义）。
        # 那样 bootelf 会把段拷到 0x0，然后照旧跳到 e_entry —— 执行的是
        # 未初始化内存，串口只留一句
        #   ## Starting application at 0x49900000 ...
        # 之后完全静默（实测 2026-12-14 上板现象）。
        # 这里统一把每个 PT_LOAD 的 p_paddr 改成 p_vaddr，幂等。
        fixed = 0
        for i in range(phnum):
            o = phoff + i * phentsize
            if o + 32 > len(buf):
                break
            if struct.unpack_from("<I", buf, o)[0] != 1:   # 只处理 PT_LOAD
                continue
            p_va, p_pa = struct.unpack_from("<II", buf, o + 8)
            if p_pa != p_va:
                struct.pack_into("<I", buf, o + 12, p_va)
                print("  p_paddr     0x%08X -> 0x%08X（= vaddr，bootelf 按这个装段）"
                      % (p_pa, p_va))
                fixed += 1
        if fixed == 0:
            print("  p_paddr     已等于 vaddr，无需修正")

        # 节表也要一起修！
        #
        # do_bootelf() 的默认分支走 load_elf_image_shdr()：
        #     if (sload && sload[1] == 'p') load_elf_image_phdr();
        #     else                          load_elf_image_shdr();   ← 默认
        # shdr 路径用的是每个节的 sh_addr，而且会跳过 sh_addr == 0 的节。
        # -pie 链接产物的 sh_addr 不一定是可直接使用的绝对地址，结果就是
        # 18 个节一个都没装进去，然后照旧跳 e_entry —— 上板现象正是
        # "## Starting application at 0x49900000 ..." 之后完全静默。
        #
        # 按 "sh_addr = p_vaddr + (sh_offset - p_offset)" 重算，让 shdr 和
        # phdr 两条路装出完全相同的镜像。只动 SHT_PROGBITS：.bss(NOBITS)
        # 由 crt0.S 自己清，bootelf 不该插手。
        shoff = struct.unpack_from("<I", buf, 32)[0]
        shentsize = struct.unpack_from("<H", buf, 46)[0]
        shnum = struct.unpack_from("<H", buf, 48)[0]
        if shoff and shentsize >= 40 and shnum and shoff + shnum * shentsize <= len(buf):
            base_va = base_off = None
            for i in range(phnum):
                o = phoff + i * phentsize
                if o + 32 > len(buf):
                    break
                if struct.unpack_from("<I", buf, o)[0] != 1:
                    continue
                _, p_off, p_va, _, _p_fsz, _p_msz, _, _ = struct.unpack_from("<8I", buf, o)
                base_va, base_off = p_va, p_off
                break
            if base_va is not None:
                fixed_sh = 0
                for i in range(shnum):
                    o = shoff + i * shentsize
                    sh_type = struct.unpack_from("<I", buf, o + 4)[0]
                    sh_flags, sh_addr, sh_offset = struct.unpack_from("<III", buf, o + 8)
                    if sh_type != 1 or not (sh_flags & 0x2):   # PROGBITS + SHF_ALLOC
                        continue
                    if sh_offset < base_off:
                        continue
                    want = base_va + (sh_offset - base_off)
                    if sh_addr != want:
                        struct.pack_into("<I", buf, o + 12, want)
                        fixed_sh += 1
                print("  节表 sh_addr 修正 %d 个（默认 bootelf 走 shdr 路径）" % fixed_sh)
        raw = bytes(buf)

    print("ELF32  入口 0x%08X  %d 个 program header" % (entry, phnum))
    if entry != want_entry:
        print("!! 入口不是 0x%08X，实际 0x%08X" % (want_entry, entry))
        sys.exit(1)
    if slot and len(raw) > slot:
        print("!! ELF %d B 超过槽 %d B" % (len(raw), slot))
        sys.exit(1)
    for i in range(phnum):
        o = phoff + i * phentsize
        if o + 32 > len(raw):
            break
        p_type, p_off, p_va, p_pa, p_fsz, p_msz, p_fl, p_al = struct.unpack_from("<8I", raw, o)
        if p_type == 1:  # PT_LOAD
            print("  LOAD off=0x%06X vaddr=0x%08X paddr=0x%08X filesz=0x%06X memsz=0x%06X"
                  % (p_off, p_va, p_pa, p_fsz, p_msz))
            if p_pa != p_va:
                print("!! 段 p_paddr != p_vaddr，bootelf 会装错地方")
                sys.exit(1)
            if slot and p_off + p_fsz > slot:
                print("!! LOAD 段越界：0x%X + 0x%X > 0x%X" % (p_off, p_fsz, slot))
                sys.exit(1)
    if slot:
        out = raw + b"\x00" * (slot - len(raw))
        print("填充        %d B 0x00" % (slot - len(raw)))
    else:
        out = raw
        print("填充        无（RAM 试跑版，保持 ELF 原样）")
    open(dst, "wb").write(out)
    print("输出 %s  %d B" % (dst, len(out)))
    sys.exit(0)

if raw[:4] == b"\x7fELF":
    print("!! ELF 不能做 lzma/raw 槽，请用 elf 模式")
    sys.exit(1)
if raw[:4] != b"\xbe\x00\x00\xea":
    print("!! 首字 %s 不是 b reset，链接基址可能不对" % raw[:4].hex())
    sys.exit(1)

limit = slot if mode == "raw" else (0xA0000 if slot <= 0x40000 else 0x120000)
if len(raw) > limit:
    print("!! 未压缩 %d B 超过上限 %d B（槽 %d B，模式 %s）" % (len(raw), limit, slot, mode))
    sys.exit(1)

if mode == "raw":
    comp = raw
    out = raw + b"\xff" * (slot - len(raw))
else:
    filters = [{
        "id": lzma.FILTER_LZMA1, "dict_size": 0x800000,
        "lc": 3, "lp": 0, "pb": 2, "mode": lzma.MODE_NORMAL,
        "nice_len": 64, "mf": lzma.MF_BT4, "depth": 0,
    }]
    comp = bytearray(lzma.compress(raw, format=lzma.FORMAT_ALONE, filters=filters))
    comp[5:13] = struct.pack("<Q", len(raw))
    if len(comp) > slot:
        print("!! 压缩后 %d B 超过槽 %d B（差 %d B）" % (len(comp), slot, len(comp) - slot))
        sys.exit(1)
    out = bytes(comp) + b"\xff" * (slot - len(comp))

open(dst, "wb").write(out)
print("%s %d B" % ("裸镜像" if mode == "raw" else "压缩流", len(comp)))
print("填充        %d B 0xFF" % (slot - len(comp)))
print("输出 %s  %d B" % (dst, len(out)))

if mode != "raw":
    back = lzma.LZMADecompressor(format=lzma.FORMAT_ALONE).decompress(out)
    print("往返校验    %s (%d B)" % ("OK" if back == raw else "失败", len(back)))
    sys.exit(0 if back == raw else 1)
PYEOF_PACK
        }

        [ -f "./u-boot" ] || {
            log_message "错误: 缺少 u-boot ELF"
            cd "$SCRIPT_DIR"
            return 1
        }

        # --------------------------------------------------------------
        # 打包前 strip。
        #
        # ./u-boot 是未 strip 的 ELF，带完整 .symtab/.strtab，几百 KB；
        # 而 0:APPSBL 槽只有 512 KiB —— 未 strip 的镜像很容易直接超槽
        # （历史上量到 516776 B，离 524288 只剩 7.5 KB）。
        # strip 只删符号表，program header / 入口 / 段数据一律不动，
        # bootelf 只读这些，加载完全不受影响。
        #
        # 注意：必须在"每次 make 之后"重新 strip。RAM 版和 APPSBL 版是两次
        # 独立编译，./u-boot 会被覆盖，strip 产物不能跨阶段复用。
        # 这个函数用 stdout 返回路径，所以里面不能调 log_message（会污染捕获）。
        # --------------------------------------------------------------
        wma302_strip() {
            if ${CROSS_COMPILE}strip ./u-boot -o ./u-boot.strip 2>>"$LOG_FILE"; then
                echo "./u-boot.strip"
            else
                echo "./u-boot"
            fi
        }

        # --------------------------------------------------------------
        # 第一步：无论选哪个目标，都先把 RAM 试跑版（0x49900000）编出来。
        # 它必须在主产物之前完成，否则换 defconfig 会冲掉主产物。
        # --------------------------------------------------------------
        log_message "编译 RAM 试跑版（链 0x49900000）"
        local ram_elf=""          # 成功时指向 output_dir 里的 .ram.elf
        local ram_ok=1
        # 注意：这里千万不能用 `make defconfig | tee -a $LOG_FILE`。
        # make 的 stdout 是二进制无关的文本，但管道会把 make 的退出码吞掉，
        # 更要紧的是 defconfig 只需看退出码、不需要往日志里灌几百行 kconfig
        # 输出——之前的写法在 CI 上还会把 "configuration written to .config"
        # 之后的成功误判成失败。改成重定向 + 只记一行结论。
        if ! make "${tplink_cfg}_ram_defconfig" > /tmp/wma302_ram_cfg.log 2>&1; then
            ram_ok=0
            log_message "警告: 切换 RAM 版 defconfig 失败，跳过 RAM 版"
            tail -n 20 /tmp/wma302_ram_cfg.log | while IFS= read -r l; do log_message "  $l"; done
        else
            log_message "  RAM 版 defconfig OK"
        fi
        if [ "$ram_ok" = "1" ]; then
            local ram_exit=0
            make V=s KCFLAGS="-Wno-error" EXTRA_CFLAGS="-Wno-error" 2>&1 | tee -a "$LOG_FILE" >/dev/null || ram_exit=$?
            if [ "$ram_exit" -ne 0 ]; then
                ram_ok=0
                log_message "警告: RAM 版编译失败（退出码 $ram_exit），主产物继续"
            fi
        fi
        if [ "$ram_ok" = "1" ]; then
            local out_ram="${output_dir}/${base_name}.ram.elf"
            local ram_pack_elf
            ram_pack_elf=$(wma302_strip)
            log_message "  RAM 版打包用 ELF: ${ram_pack_elf} ($(stat -c%s "$ram_pack_elf" 2>/dev/null) B)"
            if wma302_pack 0 elf "$ram_pack_elf" "$out_ram" 0x49900000 exec 2>&1 | tee -a "$LOG_FILE"; then
                ram_elf="$out_ram"
                log_message "RAM 试跑版: ${base_name}.ram.elf（链 0x49900000）"
                # 上板实测（2026-12-14 19:26）：原厂这个 bootelf 只解析 ELF 头
                # 拿 e_entry 然后跳过去，**不拷贝任何段**。所以必须自己把段
                # 放到 0x49900000 上：段在文件里从偏移 0x80 开始，把文件整个
                # 下到 0x49900000-0x80，段就正好落在链接地址上。
                log_message "  加载方法: tftpboot 0x498FFF80 <file>; bootelf 0x498FFF80"
            else
                rm -f "$out_ram"
                log_message "警告: RAM 版 ELF 校验失败，未产出"
            fi

            # ----------------------------------------------------------
            # 备选：裸二进制（objcopy -O binary）。
            #
            # bootelf 要解析 ELF（e_type / 段表 / p_paddr），任何一项不对就
            # 静默挂死；`go` 只做一件事——关 cache、跳到指定地址。
            # 裸镜像加载地址必须精确等于 TEXT_BASE（0x49900000），
            # 否则里面的绝对地址全错。BSS 不在 bin 里，由 crt0 自己清。
            #
            #   tftpboot 0x49900000 xxx.ram.bin
            #   go 0x49900000
            # ----------------------------------------------------------
            local out_ram_bin="${output_dir}/${base_name}.ram.bin"
            if ${CROSS_COMPILE}objcopy -O binary "$ram_pack_elf" "$out_ram_bin" 2>>"$LOG_FILE"; then
                local bin_head
                bin_head=$(od -An -tx1 -N4 "$out_ram_bin" 2>/dev/null | tr -d ' \n')
                # ARM 的 `b reset` 编码是 0xEA0000xx，小端字节序 xx 00 00 ea
                if [ "${bin_head:2}" != "0000ea" ]; then
                    log_message "  警告: 裸镜像首字是 0x${bin_head}，不是 b reset，链接基址可能不对"
                fi
                log_message "RAM 试跑裸镜像: ${base_name}.ram.bin（$(stat -c%s "$out_ram_bin" 2>/dev/null) B，go 0x49900000 启动）"

                # ----------------------------------------------------------
                # 第三条通道：uImage + bootm（standalone 类型）。
                #
                # 这条是实测唯一"原厂 bootelf/bootm 会真正装段"的路子：
                #   上板日志（2026-12-14 22:14，拿 lingyan 的 ram.uimg 试）：
                #     Load Address: 49a20000   Entry Point: 49a20000
                #     Verifying Checksum ... OK
                #     Loading Kernel Image ... OK      ← 数据真的被拷过去了
                #     FDT and ATAGS support not compiled in - hanging
                #   加载成功、只卡在跳转前的 Linux 路径检查（原厂没编 FDT/ATAGS）。
                #
                # 把类型换成 standalone，bootm 就走 do_bootm_standalone()：
                # 直接跳 Entry Point，不碰 FDT，也不需要 go 命令。
                #   -T standalone  → IH_TYPE_STANDALONE
                #   -C none        → 不压缩（原样拷）
                #   -a/-e          → 必须等于 TEXT_BASE
                # ----------------------------------------------------------
                local out_ram_uimg="${output_dir}/${base_name}.ram.uimg"
                if [ -x ./tools/mkimage ] && \
                   ./tools/mkimage -A arm -O u-boot -T standalone -C none \
                       -a 0x49900000 -e 0x49900000 \
                       -n "${tplink_label} RAM rescue" \
                       -d "$out_ram_bin" "$out_ram_uimg" >/dev/null 2>>"$LOG_FILE"; then
                    log_message "RAM 试跑 uImage: ${base_name}.ram.uimg（$(stat -c%s "$out_ram_uimg" 2>/dev/null) B）"
                    log_message "  加载方法: tftpboot 0x44000000 <file>; bootm 0x44000000"
                else
                    log_message "  警告: mkimage 打包 uImage 失败（tools/mkimage 不存在或参数不符）"
                fi
            else
                log_message "  警告: objcopy 生成裸镜像失败"
            fi
        fi

        # --------------------------------------------------------------
        # 第二步：切回 APPSBL defconfig，编主产物（链 0x4A920000）。
        # --------------------------------------------------------------
        if [ "$device_name" != "$tplink_ram_target" ]; then
            if [ "$ram_ok" = "1" ]; then
                log_message "切回 APPSBL 配置，编译主产物（链 0x4A920000）"
                if ! make "${tplink_cfg}_defconfig" > /tmp/wma302_ap_cfg.log 2>&1; then
                    log_message "错误: 切换 APPSBL defconfig 失败"
                    tail -n 20 /tmp/wma302_ap_cfg.log | while IFS= read -r l; do log_message "  $l"; done
                    cd "$SCRIPT_DIR"
                    return 1
                fi
                log_message "  APPSBL defconfig OK"
                local ap_exit=0
                make V=s KCFLAGS="-Wno-error" EXTRA_CFLAGS="-Wno-error" 2>&1 | tee -a "$LOG_FILE" >/dev/null || ap_exit=$?
                if [ "$ap_exit" -ne 0 ]; then
                    log_message "错误: 主产物编译失败（退出码 $ap_exit）"
                    cd "$SCRIPT_DIR"
                    return 1
                fi
                if [ ! -f "./u-boot" ] && [ -f "$ram_elf" ]; then
                    log_message "错误: 切回后没有 u-boot ELF"
                    cd "$SCRIPT_DIR"
                    return 1
                fi
            fi

            [ -f "./u-boot" ] || {
                log_message "错误: 缺少 u-boot ELF（主产物）"
                cd "$SCRIPT_DIR"
                return 1
            }

            # 主产物：命名与其它机型一致（${base_name}.bin），内容为
            # 0:APPSBL 格式的 ELF（入口 0x4A920000，尾部补 0x00 到 512 KiB）。
            # 格式校验在 wma302_pack 内部完成：入口/ELF 类型/LOAD 段边界任一
            # 不符都会直接失败、不产出文件。
            local out_appsbl="${output_dir}/${base_name}.bin"
            local ap_pack_elf
            ap_pack_elf=$(wma302_strip)
            log_message "  主产物打包用 ELF: ${ap_pack_elf} ($(stat -c%s "$ap_pack_elf" 2>/dev/null) B)"
            if ! wma302_pack 524288 elf "$ap_pack_elf" "$out_appsbl" 2>&1 | tee -a "$LOG_FILE"; then
                log_message "错误: APPSBL 镜像打包失败"
                cd "$SCRIPT_DIR"
                return 1
            fi
            output_file="$out_appsbl"
            log_message "主产物: ${base_name}.bin（ELF，刷 0:APPSBL @ 0x2A0000）"

            # 原始 ELF 与裸二进制留档（主产物视角）
            cp ./u-boot "$output_dir/${base_name}.elf"
            if [ -f "./u-boot.bin" ]; then
                cp ./u-boot.bin "$output_dir/${base_name}.u-boot.bin"
            fi
        else
            # 单独选 RAM 目标时，主产物就是 RAM ELF
            if [ -z "$ram_elf" ]; then
                log_message "错误: RAM 试跑版未产出"
                cd "$SCRIPT_DIR"
                return 1
            fi
            output_file="$ram_elf"
        fi
    else
        # Strip
        log_message "Strip ELF"
        local strip_cmd="${CROSS_COMPILE}strip u-boot -o u-boot.strip"
        if ! $strip_cmd 2>&1 | tee -a "$LOG_FILE"; then
            log_message "错误: Strip 失败"
            cd "$SCRIPT_DIR"
            return 1
        fi

        # 转换为 MBN
        log_message "转换 ELF 为 MBN"
        local mbn_version=$(get_platform_config "$platform" "mbn_version")
        local python_cmd="python3 -B tools/elftombn.py -f ./u-boot.strip -o ./u-boot.mbn -v ${mbn_version} -p ${platform}"
        if ! eval "$python_cmd" 2>&1 | tee -a "$LOG_FILE"; then
            log_message "错误: ELF 转 MBN 失败"
            cd "$SCRIPT_DIR"
            return 1
        fi

        # 复制并重命名文件
        log_message "复制 u-boot.mbn 到输出目录并重命名"
        if [ ! -f "./u-boot.mbn" ]; then
            log_message "错误: 文件不存在: ./u-boot.mbn"
            cd "$SCRIPT_DIR"
            return 1
        fi
        cp ./u-boot.mbn "$output_file" || {
            log_message "错误: 复制失败"
            cd "$SCRIPT_DIR"
            return 1
        }

        # 槽镜像输入留档：uboot-<平台>-<设备>-<版本>.elf / .u-boot.bin
        if [ -f "./u-boot" ] && [ -f "./u-boot.bin" ]; then
            cp ./u-boot "$output_dir/${base_name}.elf"
            cp ./u-boot.bin "$output_dir/${base_name}.u-boot.bin"
            log_message "槽镜像输入: ${base_name}.elf / ${base_name}.u-boot.bin"
        else
            log_message "警告: u-boot 或 u-boot.bin 不存在，无法产出槽镜像输入"
        fi
    fi

    # 检查并填充文件
    if [ ! -f "$output_file" ]; then
        log_message "错误: 文件不存在: $output_file"
        cd "$SCRIPT_DIR"
        return 1
    fi

    local original_size=$(stat -c%s "$output_file" 2>/dev/null || stat -f%z "$output_file" 2>/dev/null)
    local target_size=$(get_target_file_size "$device_name")
    local exceeded=0

    if [ "$target_size" -eq 0 ]; then
        log_message "不填充（RAM 试跑版保持 ELF 原样）"
    elif [ $original_size -lt $target_size ]; then
        log_message "填充文件: $original_size -> $target_size 字节"
        truncate -s $target_size "$output_file" || dd if=/dev/zero of="$output_file" bs=1 count=0 seek=$target_size
    elif [ $original_size -gt $target_size ]; then
        exceeded=1
        log_message "警告: 文件大小 ($original_size) 超过目标大小 ($target_size)!"
    else
        log_message "文件大小等于目标大小，无需填充"
    fi

    # 记录结果
    local status="成功"
    local final_size=$(stat -c%s "$output_file" 2>/dev/null || stat -f%z "$output_file" 2>/dev/null)

    if [ "$exceeded" = "1" ]; then
        status="警告"
    fi

    BUILD_RESULTS+=("$platform:$device_name:$friendly_name:$output_file:$original_size:$final_size:$target_size:$exceeded:$status")

    log_message "编译完成: $friendly_name ($device_name)"
    log_message "输出目录: $output_dir/"
    log_message "输出文件: $(basename "$output_file")"
    log_message "文件大小: $final_size 字节"

    cd "$SCRIPT_DIR"
    return 0
}

# ============================================
# 校验和计算
# ============================================

# 计算输出目录下所有 .bin 文件的 MD5 和 SHA256 校验和
calculate_checksums() {
    local output_dir=$1
    local release_version=$2

    log_message "计算校验和"

    # 检查输出目录是否存在
    if [ ! -d "$output_dir" ]; then
        log_message "错误: 输出目录不存在: $output_dir"
        return 1
    fi

    # 切换到输出目录
    cd "$output_dir" || {
        log_message "错误: 无法进入输出目录: $output_dir"
        return 1
    }

    # 检查是否有 .bin 文件
    local bin_files=($(find . -maxdepth 1 -type f -name "*.bin" 2>/dev/null | sed 's/^\.\///' | sort))
    if [ ${#bin_files[@]} -eq 0 ]; then
        log_message "警告: 输出目录中没有找到 .bin 文件"
        cd "$SCRIPT_DIR" || return 1
        return 0
    fi

    # 生成 MD5 校验和文件
    local md5_file="${output_dir}/md5-${release_version}.txt"
    log_message "MD5 校验和文件: $(basename "$md5_file")"

    # 清空或创建文件
    > "$md5_file"

    # 计算每个文件的 MD5
    for bin_file in "${bin_files[@]}"; do
        local file_name=$(basename "$bin_file")
        if command -v md5sum >/dev/null 2>&1; then
            md5sum "$bin_file" 2>/dev/null >> "$md5_file"
        else
            log_message "警告: 未找到 md5sum 命令，跳过 MD5 计算"
            echo "ERROR: md5 command not found" >> "$md5_file"
            break
        fi
    done

    # 生成 SHA256 校验和文件
    local sha256_file="${output_dir}/sha256-${release_version}.txt"
    log_message "SHA256 校验和文件: $(basename "$sha256_file")"

    # 清空或创建文件
    > "$sha256_file"

    # 计算每个文件的 SHA256
    for bin_file in "${bin_files[@]}"; do
        local file_name=$(basename "$bin_file")
        if command -v sha256sum >/dev/null 2>&1; then
            sha256sum "$bin_file" 2>/dev/null >> "$sha256_file"
        else
            log_message "警告: 未找到 sha256sum 命令，跳过 SHA256 计算"
            echo "ERROR: sha256sum command not found" >> "$sha256_file"
            break
        fi
    done

    cd "$SCRIPT_DIR" || return 1

    return 0
}

# ============================================
# Release Notes 生成
# ============================================

# 生成 Release Notes
generate_release_notes() {
    local output_dir=$1
    local release_version=$2

    # 检查是否在 GitHub Actions 环境中
    if ! is_github_actions; then
        return 0
    fi

    log_message "生成 Release Notes"

    # 文件路径
    local source_file="${SCRIPT_DIR}/doc/RELEASE.md"
    local target_file="${output_dir}/release-${release_version}.md"

    # 复制源文件内容到目标文件
    if [ -f "$source_file" ]; then
        cat "$source_file" > "$target_file"
    fi

    # 检查 BUILD_RESULTS 是否有数据
    if [ ${#BUILD_RESULTS[@]} -eq 0 ]; then
        log_message "警告: 没有编译结果可添加到 Release Notes"
        return 0
    fi

    # 获取 GitHub 仓库信息
    local github_repo="${GITHUB_REPOSITORY:-unknown/unknown}"
    local github_tag="${release_version}"

    # 表格标题
    cat >> "$target_file" << 'EOF'

## 文件下载

| 平台名称 | 设备名称 | 设备型号 | 下载链接 |
|:--------|:--------|:--------|:--------|
EOF

    # 添加表格行
    for result in "${BUILD_RESULTS[@]}"; do
        IFS=':' read -r platform device_name friendly_name output_file original_size final_size target_size exceeded status <<< "$result"

        # 构建下载链接
        local file_name=$(basename "$output_file")
        local download_url="https://github.com/${github_repo}/releases/download/${github_tag}/${file_name}"
        local download_link="[点击下载](${download_url})"

        # 转义表格中的特殊字符（如管道符）
        local platform_safe=$(echo "$platform" | sed 's/|/\\|/g')
        local friendly_name_safe=$(echo "$friendly_name" | sed 's/|/\\|/g')
        local device_name_safe=$(echo "$device_name" | sed 's/|/\\|/g')

        # 添加到表格
        printf "| %s | %s | %s | %s |\n" \
            "$platform_safe" \
            "$friendly_name_safe" \
            "$device_name_safe" \
            "$download_link" >> "$target_file"
    done

    log_message "Release Notes 文件: $(basename "$target_file")"
    return 0
}

# ============================================
# 编译总结
# ============================================

show_build_summary() {
    local output_dir=$1

    log_echo ""
    log_echo "=========================================="
    log_echo "编译总结"
    log_echo "=========================================="

    log_echo ""
    log_echo "输出目录: ${output_dir}/"

    local total=${#BUILD_RESULTS[@]}
    local success=0
    local warning=0
    local failed=0
    local separator="------------------------------------------------------------------------------------------------------------------------------------"

    log_echo ""
    log_echo "$separator"
    log_printf "%-33s %-21s %-21s %-22s %-10s %-s\n" "设备" "原始大小" "最终大小" "目标大小" "状态" "输出文件"
    log_echo "$separator"

    for result in "${BUILD_RESULTS[@]}"; do
        IFS=':' read -r platform device_name friendly_name output_file original_size final_size target_size exceeded status <<< "$result"

        local status_icon="✓"

        if [ "$status" = "成功" ]; then
            success=$((success + 1))
        elif [ "$status" = "警告" ]; then
            status_icon="⚠"
            warning=$((warning + 1))
        else
            status_icon="x"
            status="失败"
            failed=$((failed + 1))
        fi

        log_printf "%-30s %-16s %-16s %-15s %-13s %-s\n" \
            "$friendly_name" \
            "${original_size} Bytes" \
            "${final_size} Bytes" \
            "${target_size} Bytes" \
            "$status_icon $status" \
            "$(basename "$output_file")"
    done

    log_echo "$separator"
    log_echo "总计: $total"
    log_echo "成功: $success"
    log_echo "警告: $warning"
    log_echo "失败: $failed"

    # 输出目录实际落盘的文件（防止"总结说成功、目录里却是空的"）
    if [ -d "$output_dir" ]; then
        log_echo ""
        log_echo "输出目录文件:"
        local listed=0
        while IFS= read -r f; do
            log_echo "  $(basename "$f")  $(stat -c%s "$f" 2>/dev/null || stat -f%z "$f" 2>/dev/null) B"
            listed=$((listed + 1))
        done < <(find "$output_dir" -maxdepth 1 -type f ! -name '*.md' ! -name '*.txt' ! -name '*.log' | sort)
        if [ "$listed" -eq 0 ]; then
            log_echo "  （空）"
        fi
    fi

    if [ $failed -gt 0 ]; then
        log_echo ""
        log_echo "失败的设备:"
        for result in "${BUILD_RESULTS[@]}"; do
            IFS=':' read -r platform device_name friendly_name output_file original_size final_size target_size exceeded status <<< "$result"
            if [ "$status" != "成功" ] && [ "$status" != "警告" ]; then
                log_echo "  - $friendly_name ($device_name)"
            fi
        done
    fi

    if ensure_log_dir; then
        echo "" >> "$LOG_FILE"
        echo "==========================================" >> "$LOG_FILE"
        echo "编译结束时间: $(TZ=UTC-8 date '+%Y-%m-%d %H:%M:%S')" >> "$LOG_FILE"
        echo "==========================================" >> "$LOG_FILE"
    fi
}

# ============================================
# 压缩输出目录
# ============================================

# 在 GitHub Actions 环境下压缩输出目录
compress_output_directory() {
    local output_dir=$1
    local release_version=$2

    # 检查是否在 GitHub Actions 环境中
    if ! is_github_actions; then
        return 0
    fi

    echo ""
    echo "压缩输出目录"

    # 检查输出目录是否存在
    if [ ! -d "$output_dir" ]; then
        echo "错误: 输出目录不存在: $output_dir"
        return 1
    fi

    # 进入输出目录的父目录
    local parent_dir=$(dirname "$output_dir")
    local dir_name=$(basename "$output_dir")

    if command -v zip >/dev/null 2>&1; then
        # 使用 zip 命令压缩（保留目录结构）
        echo "使用 zip 压缩: ${dir_name}/"
        local temp_zip="${parent_dir}/uboot-all-${release_version}.zip.tmp"
        local final_zip="${output_dir}/uboot-all-${release_version}.zip"

        cd "$parent_dir" || {
            echo "错误: 无法进入目录: $parent_dir"
            return 1
        }

        # 在父目录生成压缩文件，排除已存在的压缩文件
        local zip_output
        zip_output=$(zip -r "$temp_zip" "$dir_name" -x "*.zip" "*.tar.gz" 2>&1)
        local zip_exit_code=$?

        if [ $zip_exit_code -eq 0 ] && [ -f "$temp_zip" ]; then
            # 移动压缩文件到输出目录
            if mv "$temp_zip" "$final_zip" 2>/dev/null; then
                local zip_size=$(stat -c%s "$final_zip" 2>/dev/null || stat -f%z "$final_zip" 2>/dev/null)
                echo "压缩完成: $(basename "$final_zip") ($(numfmt --to=iec $zip_size 2>/dev/null || echo "$zip_size bytes"))"
                cd "$SCRIPT_DIR" || return 1
                return 0
            else
                echo "错误: 无法移动压缩文件到输出目录"
                rm -f "$temp_zip" 2>/dev/null
                cd "$SCRIPT_DIR" || return 1
                return 1
            fi
        else
            echo "错误: zip 压缩失败 (退出码: $zip_exit_code)"
            if [ -n "$zip_output" ]; then
                echo "zip 错误信息: $zip_output"
            fi
            rm -f "$temp_zip" 2>/dev/null
            cd "$SCRIPT_DIR" || return 1
            return 1
        fi
    else
        # 如果 zip 命令不可用，尝试使用 tar
        echo "使用 tar 压缩: ${dir_name}/"
        local temp_tar="${parent_dir}/uboot-all-${release_version}.tar.gz.tmp"
        local final_tar="${output_dir}/uboot-all-${release_version}.tar.gz"

        cd "$parent_dir" || {
            echo "错误: 无法进入目录: $parent_dir"
            return 1
        }

        # 在父目录生成压缩文件，排除已存在的压缩文件
        local tar_output
        tar_output=$(tar -czf "$temp_tar" --exclude="*.tar.gz" --exclude="*.zip" "$dir_name" 2>&1)
        local tar_exit_code=$?

        if [ $tar_exit_code -eq 0 ] && [ -f "$temp_tar" ]; then
            # 移动压缩文件到输出目录
            if mv "$temp_tar" "$final_tar" 2>/dev/null; then
                local tar_size=$(stat -c%s "$final_tar" 2>/dev/null || stat -f%z "$final_tar" 2>/dev/null)
                echo "压缩完成: $(basename "$final_tar") ($(numfmt --to=iec $tar_size 2>/dev/null || echo "$tar_size bytes"))"
                cd "$SCRIPT_DIR" || return 1
                return 0
            else
                echo "错误: 无法移动压缩文件到输出目录"
                rm -f "$temp_tar" 2>/dev/null
                cd "$SCRIPT_DIR" || return 1
                return 1
            fi
        else
            echo "错误: tar 压缩失败 (退出码: $tar_exit_code)"
            if [ -n "$tar_output" ]; then
                echo "tar 错误信息: $tar_output"
            fi
            rm -f "$temp_tar" 2>/dev/null
            cd "$SCRIPT_DIR" || return 1
            return 1
        fi
    fi
}

# ============================================
# 多设备编译控制
# ============================================

build_targets() {
    local target=$1

    local git_version=$(get_git_version)
    local unified_time=$(TZ=UTC-8 date +"%s")
    local compile_date=$(TZ=UTC-8 date -d "@$unified_time" +"%y.%m.%d-%H.%M.%S")
    local uboot_date=$(TZ=UTC-8 date -d "@$unified_time" +"%y%m%d_%H%M%S")
    local uboot_version="${uboot_date}_${git_version}"
    local release_version="${compile_date}-${git_version}"
    local output_dir="${SCRIPT_DIR}/bin/${release_version}"

    export _RELEASE_VERSION_="$release_version"

    if [ ! -d "$output_dir" ]; then
        mkdir -p "$output_dir"
    fi

    # 初始化日志
    init_logging "$output_dir" "$release_version"

    log_echo "版本信息: $release_version"

    # 确定要编译的设备列表
    local devices=()

    case "$target" in
        "all")
            log_echo "编译目标: 所有设备"
            devices=($(get_all_devices))
            ;;
        *)
            # 检查是否为平台名
            if [ -n "$(get_platform_config "$target" "mbn_version")" ]; then
                log_echo "编译目标: $target 平台下的所有设备"
                devices=($(get_devices_by_platform "$target"))
            else
                # 单设备编译
                if [ -n "$(get_device_config "$target" "platform")" ]; then
                    log_echo "编译目标: 单个设备"
                    devices=("$target")
                else
                    log_echo "错误: 未知目标 '$target'"
                    return 1
                fi
            fi
            ;;
    esac

    if [ ${#devices[@]} -eq 0 ]; then
        log_echo "错误: 没有找到任何设备"
        return 1
    fi

    log_echo "设备数量: ${#devices[@]}"
    log_echo ""

    # 清空结果记录
    BUILD_RESULTS=()

    # 编译每个设备
    local success_count=0
    local fail_count=0

    for device in "${devices[@]}"; do
        if compile_device "$device" "$uboot_version" "$output_dir"; then
            success_count=$((success_count + 1))
        else
            local device_config=$(get_device_config "$device" "all")
            IFS=':' read -r platform device_name config_name friendly_name <<< "$device_config"
            BUILD_RESULTS+=("$platform:$device_name:$friendly_name:-:-:-:-:-:失败")
            fail_count=$((fail_count + 1))
            log_message "设备 $device 编译失败"
        fi
        log_message ""
    done

    # 计算校验和
    calculate_checksums "$output_dir" "$release_version"

    # 生成 Release Notes（仅在 GitHub Actions 环境下）
    generate_release_notes "$output_dir" "$release_version"

    # 显示总结
    show_build_summary "$output_dir"

    # 压缩输出目录（仅在 GitHub Actions 环境下）
    compress_output_directory "$output_dir" "$release_version"

    return 0
}

# ============================================
# 帮助信息
# ============================================

# 获取所有平台列表（去重）
get_platform_list() {
    local platforms=()
    local seen_platforms=""

    for device in "${DEVICE_LIST[@]}"; do
        IFS=':' read -r platform dev_name config_name friendly_name <<< "$device"
        # 检查是否已存在
        if [[ ! "$seen_platforms" =~ (^|:)$platform(:|$) ]]; then
            platforms+=("$platform")
            seen_platforms="${seen_platforms}:${platform}:"
        fi
    done

    echo "${platforms[@]}"
}

# 打印设备列表（格式化）
print_device_list() {
    echo "支持的设备:"

    # 获取所有平台并排序
    local platforms=($(get_platform_list))

    # 按字母顺序排序
    IFS=$'\n' platforms=($(sort <<<"${platforms[*]}"))
    unset IFS

    for platform in "${platforms[@]}"; do
        echo "  $platform:"

        # 获取该平台下的所有设备
        local devices=($(get_devices_by_platform "$platform"))

        # 按字母顺序排序设备
        IFS=$'\n' devices=($(sort <<<"${devices[*]}"))
        unset IFS

        for device in "${devices[@]}"; do
            # 获取设备的友好名
            local friendly_name=$(get_device_config "$device" "friendly_name")
            printf "    %-25s %-s\n" "$device" "$friendly_name"
        done
        echo ""
    done
}

show_help() {
    echo "用法: ${BASH_SOURCE[0]} [命令] [参数]"
    echo ""
    echo "命令:"
    echo "  build <目标>            编译指定的目标"
    echo "  setup_env               在当前 Shell 中设置编译环境 (需使用 source 执行)"
    echo "  check_deps              检查编译所需的依赖"
    echo "  install_deps            安装编译所需的依赖 (需要 root 权限)"
    echo "  clean_cache             清理编译缓存"
    echo "  help                    显示此帮助信息"
    echo ""
    echo "编译目标:"
    echo "  all                     编译所有设备"
    echo "  <平台名>                编译指定平台下的所有设备"
    echo "  <设备名>                编译指定的单个设备"
    echo ""
    echo "支持的平台:"
    echo "  ipq50xx, ipq53xx, ipq60xx, ipq807x"
    echo ""

    print_device_list

    echo ""
    echo "示例:"
    echo "  ${BASH_SOURCE[0]} build all                     编译所有设备"
    echo "  ${BASH_SOURCE[0]} build ipq60xx                 编译 IPQ60xx 平台下的所有设备"
    echo "  ${BASH_SOURCE[0]} build jdcloud_re-ss-01        编译 JDCloud AX1800 Pro (Arthur)"
    echo "  source ${BASH_SOURCE[0]} setup_env              在当前 Shell 中设置编译环境"
    echo "  ${BASH_SOURCE[0]} check_deps                    检查编译所需的依赖"
    echo "  sudo ${BASH_SOURCE[0]} install_deps             安装编译所需的依赖"
}

# ============================================
# 主程序入口
# ============================================

main() {
    local cmd="${1:-help}"
    shift || true

    case "$cmd" in
        "build")
            if [ -z "$1" ]; then
                echo "错误: 缺少编译目标"
                echo "使用 '${BASH_SOURCE[0]} help' 查看帮助"
                return 1
            fi
            build_targets "$1"
            ;;
        "setup_env")
            setup_env "$@"
            ;;
        "check_deps"|"check_dependencies")
            check_dependencies
            ;;
        "install_deps"|"install_dependencies")
            install_dependencies
            ;;
        "clean_cache")
            clean_cache
            ;;
        "help"|"")
            show_help
            ;;
        *)
            echo "错误: 未知命令 '$cmd'"
            echo "使用 '${BASH_SOURCE[0]} help' 查看帮助"
            return 1
            ;;
    esac
}

# 脚本入口
main "$@"
