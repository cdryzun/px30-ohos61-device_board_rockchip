#!/bin/bash
set -e

pushd "${1}"
ROOT_DIR="${5}"
export PRODUCT_PATH="${4}"
export DEVICE_COMPANY="${6}"
export DEVICE_NAME="${7}"
export PRODUCT_COMPANY="${8}"
KERNEL_VERSION="${9}"
KERNEL_FORM="${10}"
KERNEL_PROD="${11}"
ENABLE_LTO_O0="${12}"
OUT_IMAGES_DIR="${2}"
BUILD_SCRIPT_PATH="${3}"

KERNEL_SRC_TMP_PATH="${ROOT_DIR}/out/kernel/src_tmp/${KERNEL_VERSION}"
KERNEL_OBJ_TMP_PATH="${ROOT_DIR}/out/kernel/OBJ/${KERNEL_VERSION}"
KERNEL_SOURCE="${ROOT_DIR}/kernel/linux/${KERNEL_VERSION}"
KERNEL_PATCH_PATH="${ROOT_DIR}/kernel/linux/patches/${KERNEL_VERSION}"
KERNEL_PATCH="${ROOT_DIR}/kernel/linux/patches/${KERNEL_VERSION}/rk3568_patch/kernel.patch"

NEWIP_PATCH_FILE="${ROOT_DIR}/kernel/linux/common_modules/newip/apply_newip.sh"
TZDRIVER_PATCH_FILE="${ROOT_DIR}/kernel/linux/common_modules/tzdriver/apply_tzdriver.sh"
XPM_PATCH_FILE="${ROOT_DIR}/kernel/linux/common_modules/xpm/apply_xpm.sh"
CED_PATCH_FILE="${ROOT_DIR}/kernel/linux/common_modules/container_escape_detection/apply_ced.sh"
HIDEADDR_PATCH_FILE="${ROOT_DIR}/kernel/linux/common_modules/memory_security/apply_hideaddr.sh"
QOS_AUTH_PATCH_FILE="${ROOT_DIR}/kernel/linux/common_modules/qos_auth/apply_qos_auth.sh"
UNIFIED_COLLECTION_PATCH_FILE="${ROOT_DIR}/kernel/linux/common_modules/ucollection/apply_ucollection.sh"
CODE_SIGN_PATCH_FILE="${ROOT_DIR}/kernel/linux/common_modules/code_sign/apply_code_sign.sh"
DEC_PATCH_FILE="${ROOT_DIR}/kernel/linux/common_modules/dec/apply_dec.sh"

HARMONY_CONFIG_PATH="${ROOT_DIR}/kernel/linux/config/${KERNEL_VERSION}"
DEVICE_CONFIG_PATH="${ROOT_DIR}/kernel/linux/config/${KERNEL_VERSION}/${DEVICE_NAME}"
DEFCONFIG_BASE_FILE="${HARMONY_CONFIG_PATH}/base_defconfig"
DEFCONFIG_TYPE_FILE="${HARMONY_CONFIG_PATH}/type/standard_defconfig"
DEFCONFIG_FORM_FILE="${HARMONY_CONFIG_PATH}/form/${KERNEL_FORM}_defconfig"
DEFCONFIG_ARCH_FILE="${DEVICE_CONFIG_PATH}/arch/arm64_defconfig"
DEFCONFIG_PROC_FILE="${DEVICE_CONFIG_PATH}/product/${KERNEL_PROD}_defconfig"

export KBUILD_OUTPUT="${KERNEL_OBJ_TMP_PATH}"
export PATH="${ROOT_DIR}/prebuilts/clang/ohos/linux-x86_64/llvm/bin/:${ROOT_DIR}/prebuilts/gcc/linux-x86/aarch64/gcc-linaro-7.5.0-2019.12-x86_64_aarch64-linux-gnu/bin/:${PATH}"

mkdir -p "${ROOT_DIR}/out/kernel/checkpoint"

function copy_and_patch_kernel_source()
{
    rm -rf "${KERNEL_SRC_TMP_PATH}" "${KERNEL_OBJ_TMP_PATH}"
    mkdir -p "${KERNEL_SRC_TMP_PATH}" "${KERNEL_OBJ_TMP_PATH}"
    cp -arf "${KERNEL_SOURCE}"/* "${KERNEL_SRC_TMP_PATH}/"
    python3 "${BUILD_SCRIPT_PATH}/kernel/patch_bcmdhd_mac.py" "${KERNEL_SRC_TMP_PATH}/drivers/net/wireless/rockchip_wlan/rkwifi/bcmdhd_wifi6/dhd_linux.c"
python3 "${BUILD_SCRIPT_PATH}/kernel/patch_panfrost_prime.py" "${KERNEL_SRC_TMP_PATH}"
cd "${KERNEL_SRC_TMP_PATH}"

    bash "${ROOT_DIR}/drivers/hdf_core/adapter/khdf/linux/patch_hdf.sh" "${ROOT_DIR}" "${KERNEL_SRC_TMP_PATH}" "${KERNEL_PATCH_PATH}" "rk3568"
    if [ "${KERNEL_VERSION}" == "linux-6.6" ]; then
        sed -i 's/<stdarg.h>/<linux\/stdarg.h>/' "${KERNEL_SRC_TMP_PATH}/bounds_checking_function/include/securec.h"
    fi

    patch -p1 < "${KERNEL_PATCH}"
    sed -i "s|rockchip-oh/|rockchip/|g" sound/soc/Makefile sound/soc/Kconfig
    sed -i "s/depends on MFD_RK8XX || COMPILE_TEST/depends on MFD_RK8XX || MFD_RK808 || COMPILE_TEST/g" sound/soc/codecs/Kconfig
    # Linux 6.6 moved snd_soc_dai_driver.probe into snd_soc_dai_ops.probe
    python3 -c '
p="sound/soc/rockchip-oh/rockchip_i2s.c"
s=open(p).read()
o="\t.trigger = rockchip_i2s_trigger,\n};\n\nstatic struct snd_soc_dai_driver rockchip_i2s_dai = {\n\t.probe = rockchip_i2s_dai_probe,"
n="\t.probe = rockchip_i2s_dai_probe,\n\t.trigger = rockchip_i2s_trigger,\n};\n\nstatic struct snd_soc_dai_driver rockchip_i2s_dai = {"
if o in s: open(p,"w").write(s.replace(o,n,1))
' 

    for pscript in \
        "$NEWIP_PATCH_FILE" "$TZDRIVER_PATCH_FILE" "$XPM_PATCH_FILE" \
        "$CED_PATCH_FILE" "$QOS_AUTH_PATCH_FILE" "$HIDEADDR_PATCH_FILE" \
        "$UNIFIED_COLLECTION_PATCH_FILE" "$CODE_SIGN_PATCH_FILE" "$DEC_PATCH_FILE"; do
        if [ -f "$pscript" ]; then
            bash "$pscript" "${ROOT_DIR}" "${KERNEL_SRC_TMP_PATH}" "rk3568" "${KERNEL_VERSION}"
        fi
    done

    # Stage 2 NetCam patches (SCLK_MAC_REFOUT, OV5695 pwdn/id, RKISP1 private UAPI)
    for np in "${BUILD_SCRIPT_PATH}/kernel/patches/"000*.patch; do
        if [ -f "$np" ] && patch -p1 --dry-run -s -N < "$np" 2>/dev/null; then
            patch -p1 -N < "$np"
        fi
    done

    cp -rf "${BUILD_SCRIPT_PATH}/kernel/logo"* "${KERNEL_SRC_TMP_PATH}/"
    cp -rf "${BUILD_SCRIPT_PATH}/kernel/dts/"* "${KERNEL_SRC_TMP_PATH}/arch/arm64/boot/dts/rockchip/"
    if ! grep -q "px30-evb-ddr3-v10-ohos.dtb" "${KERNEL_SRC_TMP_PATH}/arch/arm64/boot/dts/rockchip/Makefile"; then
        echo 'dtb-$(CONFIG_ARCH_ROCKCHIP) += px30-evb-ddr3-v10-ohos.dtb' >> "${KERNEL_SRC_TMP_PATH}/arch/arm64/boot/dts/rockchip/Makefile"
    fi

    [ ! -f "$DEFCONFIG_FORM_FILE" ] && DEFCONFIG_FORM_FILE=""
    [ ! -f "$DEFCONFIG_PROC_FILE" ] && DEFCONFIG_PROC_FILE=""
    bash "${ROOT_DIR}/kernel/linux/${KERNEL_VERSION}/scripts/kconfig/merge_config.sh" \
        -O "${KERNEL_SRC_TMP_PATH}/arch/arm64/configs/" -m \
        "${DEFCONFIG_BASE_FILE}" "${DEFCONFIG_TYPE_FILE}" ${DEFCONFIG_FORM_FILE} "${DEFCONFIG_ARCH_FILE}" ${DEFCONFIG_PROC_FILE}
    mv "${KERNEL_SRC_TMP_PATH}/arch/arm64/configs/.config" "${KERNEL_SRC_TMP_PATH}/arch/arm64/configs/rockchip_linux_defconfig"

    for arg in "$@"; do
        if [ "$arg" = "is_release" ]; then
            "${KERNEL_SOURCE}/scripts/config" --file "${KERNEL_SRC_TMP_PATH}/arch/arm64/configs/rockchip_linux_defconfig" -d CONFIG_SECURITY_SELINUX_DEVELOP
        fi
    done
}

if [ ! -f "${KERNEL_SRC_TMP_PATH}/.px30_patched" ]; then
    copy_and_patch_kernel_source "$@"
    touch "${KERNEL_SRC_TMP_PATH}/.px30_patched"
else
    cp -rf "${BUILD_SCRIPT_PATH}/kernel/dts/"* "${KERNEL_SRC_TMP_PATH}/arch/arm64/boot/dts/rockchip/"
    [ ! -f "$DEFCONFIG_FORM_FILE" ] && DEFCONFIG_FORM_FILE=""
    [ ! -f "$DEFCONFIG_PROC_FILE" ] && DEFCONFIG_PROC_FILE=""
    bash "${ROOT_DIR}/kernel/linux/${KERNEL_VERSION}/scripts/kconfig/merge_config.sh" \
        -O "${KERNEL_SRC_TMP_PATH}/arch/arm64/configs/" -m \
        "${DEFCONFIG_BASE_FILE}" "${DEFCONFIG_TYPE_FILE}" ${DEFCONFIG_FORM_FILE} "${DEFCONFIG_ARCH_FILE}" ${DEFCONFIG_PROC_FILE}
    mv "${KERNEL_SRC_TMP_PATH}/arch/arm64/configs/.config" "${KERNEL_SRC_TMP_PATH}/arch/arm64/configs/rockchip_linux_defconfig"
fi

cd "${KERNEL_SRC_TMP_PATH}"
CPUs=$(nproc)
MAKE_CMD="make LLVM=1 LLVM_IAS=1 CROSS_COMPILE=aarch64-linux-gnu- ARCH=arm64"
[ "${ENABLE_LTO_O0}" == "enable_lto_O0" ] && MAKE_CMD="${MAKE_CMD} KCFLAGS=-Wl,--lto-O0"

${MAKE_CMD} rockchip_linux_defconfig
${MAKE_CMD} modules_prepare
${MAKE_CMD} px30-evb-ddr3-v10-ohos.img -j"${CPUs}"

mkdir -p "${OUT_IMAGES_DIR}" "${KERNEL_SRC_TMP_PATH}/boot_linux"
cp -f "${KERNEL_OBJ_TMP_PATH}/arch/arm64/boot/Image" "${OUT_IMAGES_DIR}/Image"
cp -f "${KERNEL_OBJ_TMP_PATH}/arch/arm64/boot/dts/rockchip/px30-evb-ddr3-v10-ohos.dtb" "${OUT_IMAGES_DIR}/px30-evb-ddr3-v10-ohos.dtb"
cp -f "${KERNEL_OBJ_TMP_PATH}/resource.img" "${OUT_IMAGES_DIR}/resource.img"
cp -f "${BUILD_SCRIPT_PATH}/loader/MiniLoaderAll.bin" "${OUT_IMAGES_DIR}/MiniLoaderAll.bin"
cp -f "${BUILD_SCRIPT_PATH}/loader/uboot.img" "${OUT_IMAGES_DIR}/uboot.img"
cp -f "${BUILD_SCRIPT_PATH}/loader/trust.img" "${OUT_IMAGES_DIR}/trust.img"
cp -f "${BUILD_SCRIPT_PATH}/loader/parameter.txt" "${OUT_IMAGES_DIR}/parameter.txt"
cp -f "${BUILD_SCRIPT_PATH}/loader/config.cfg" "${OUT_IMAGES_DIR}/config.cfg"

touch "${ROOT_DIR}/out/kernel/checkpoint/compile_check"
popd
echo "PX30 kernel build finished successfully."
