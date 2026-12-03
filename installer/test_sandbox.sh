#!/usr/bin/env bash
set -euo pipefail

# Real-environment end-to-end sandbox test for Paithosh.
# Runs the exact README curl installer inside an isolated ephemeral user
# without touching your main user's files, and lets you log in to view the UI.
#
# Usage:
#   ./installer/test_sandbox.sh          # Create clean user & run curl installer
#   ./installer/test_sandbox.sh --gui    # Create clean user with empty Hyprland for manual GUI installer test
#   ./installer/test_sandbox.sh --clean  # Remove the test user & all its files

TEST_USER="paithosh-tester"
TEST_HOME="/home/${TEST_USER}"
SUDOERS_FILE="/etc/sudoers.d/99-${TEST_USER}"
INSTALL_URL="https://raw.githubusercontent.com/paithon5959/paithosh/master/install.sh"

MODE="curl"
case "${1:-}" in
    "") MODE="curl" ;;
    --gui) MODE="gui" ;;
    --clean) MODE="clean" ;;
    -h|--help)
        sed -n '4,11p' "$0" | sed 's/^# \{0,1\}//'
        exit 0
        ;;
    *)
        echo "[paithosh-sandbox] Tùy chọn không hợp lệ: $1 (dùng --help để xem hướng dẫn)" >&2
        exit 2
        ;;
esac

if [[ "$EUID" -ne 0 ]]; then
    echo "[paithosh-sandbox] Cần quyền sudo để quản lý user test cô lập."
    exec sudo "$0" "$@"
fi

cleanup_user() {
    echo "[+] Đang dọn dẹp user '$TEST_USER' và toàn bộ dữ liệu tạm..."
    pkill -u "$TEST_USER" 2>/dev/null || true
    userdel -r "$TEST_USER" 2>/dev/null || true
    rm -f "$SUDOERS_FILE"
    echo "[✓] Đã xóa sạch! Hệ thống chính không bị ảnh hưởng."
}

if [[ "$MODE" == "clean" ]]; then
    cleanup_user
    exit 0
fi

echo "=================================================="
if [[ "$MODE" == "gui" ]]; then
    echo "   PAITHOSH SANDBOX: TEST INSTALLER GUI (TRỐNG)   "
else
    echo "   PAITHOSH SANDBOX: TEST END-TO-END BẰNG CURL    "
fi
echo "=================================================="

if id "$TEST_USER" &>/dev/null; then
    echo "[-] Phát hiện user test cũ ($TEST_USER), đang reset..."
    cleanup_user
fi

# Thêm các group cần thiết cho Wayland/Hyprland nếu tồn tại
EXTRA_GROUPS=()
for grp in video input render; do
    if getent group "$grp" >/dev/null 2>&1; then
        EXTRA_GROUPS+=("$grp")
    fi
done

echo "[+] Tạo user sạch: $TEST_USER (Home: $TEST_HOME)..."
if [[ ${#EXTRA_GROUPS[@]} -gt 0 ]]; then
    IFS=','
    useradd -m -G "${EXTRA_GROUPS[*]}" -s /bin/bash "$TEST_USER"
    unset IFS
else
    useradd -m -s /bin/bash "$TEST_USER"
fi
echo "${TEST_USER}:123" | chpasswd

echo "[+] Cấp quyền sudo tạm thời cho $TEST_USER..."
if [[ "$MODE" == "gui" ]]; then
    echo "${TEST_USER} ALL=(ALL) ALL" > "$SUDOERS_FILE"
else
    echo "${TEST_USER} ALL=(ALL) NOPASSWD: ALL" > "$SUDOERS_FILE"
fi
chmod 0440 "$SUDOERS_FILE"

if [[ "$MODE" == "gui" ]]; then
    echo ""
    echo "=================================================="
    echo "   USER SẠCH '$TEST_USER' ĐÃ SẴN SÀNG (HYPRLAND TRỐNG)!"
    echo "=================================================="
    echo "Cách test Installer GUI thủ công:"
    echo "  1. Trên KDE, chọn Switch User (hoặc Logout)."
    echo "  2. Ở màn hình đăng nhập (SDDM/GDM), chọn user: $TEST_USER (Pass: 123)"
    echo "  3. Chọn session: Hyprland -> Đăng nhập vào Hyprland trống."
    echo "  4. Mở terminal (mặc định Hyprland: Super + Q nếu có kitty) và tự nhập lệnh test:"
    echo "       curl -fsSL '$INSTALL_URL' | bash"
    echo "     (hoặc ép chế độ GUI: curl -fsSL '$INSTALL_URL' | bash -s -- --gui)"
    echo "     (Khi dialog sudo hiện lên trong GUI, nhập mật khẩu: 123)"
    echo ""
    echo "Khi test xong và quay lại user chính, chạy lệnh sau để xóa sạch:"
    echo "  ./installer/test_sandbox.sh --clean"
    echo "=================================================="
    exit 0
fi

echo ""
echo "=================================================="
echo "   ĐANG CHẠY INSTALLER TỪ GITHUB (CURL)..."
echo "   URL: $INSTALL_URL"
echo "=================================================="

su - "$TEST_USER" -c "curl -fsSL '$INSTALL_URL' | bash"

SHELL_REPO="${TEST_HOME}/.local/share/paithosh"
if [[ -d "${SHELL_REPO}/.git" ]]; then
    echo ""
    echo "[+] Đang lùi repo shell về trước 2 commits để test tính năng update shell..."
    su - "$TEST_USER" -c "
        cd '$SHELL_REPO' && \
        git fetch --depth=3 origin master && \
        git reset --hard HEAD~2
    " || echo "[!] Không thể lùi commit (có thể repo chưa đủ lịch sử commit)."
fi

echo ""
echo "=================================================="
echo "   CÀI ĐẶT HOÀN TẤT TRÊN USER '$TEST_USER'!"
echo "=================================================="
echo "Cách xem giao diện (UI) trên môi trường test:"
echo "  1. Trên KDE, chọn Switch User (hoặc Logout)."
echo "  2. Ở màn hình đăng nhập (SDDM/GDM), chọn user: $TEST_USER (Pass: 123)"
echo "  3. Chọn session: Hyprland -> Đăng nhập để xem giao diện thật."
echo ""
echo "Khi xem xong và quay lại user chính, chạy lệnh sau để xóa sạch:"
echo "  ./installer/test_sandbox.sh --clean"
echo "=================================================="

read -r -p "Bạn có muốn XÓA SẠCH ngay bây giờ không? (Chọn 'n' nếu muốn giữ để login xem UI) [y/N]: " CONFIRM
CONFIRM="${CONFIRM:-N}"

if [[ "$CONFIRM" =~ ^[Yy]$ ]]; then
    cleanup_user
else
    echo "[!] Đã giữ lại '$TEST_USER'. Nhớ chạy './installer/test_sandbox.sh --clean' sau khi test xong."
fi
