#requires -Version 5.1
<#
    PS5 Remote ESP32 - one-click end-user setup (Windows PowerShell 5.1)
    Launched by setup_esp32.bat in the release / repository folder.

    Steps:
      choose language (Tiếng Việt / English) ->
      prerequisites -> read controller + console Bluetooth addresses over USB ->
      Wi-Fi -> Telegram bot wizard (auto-detects chat id) -> optional extras ->
      flash ps5-remote-factory.bin -> push settings through the setup access point ->
      summary and test instructions.

    Pass -Language en (or vi) to skip the language question.
#>
[CmdletBinding()]
param(
    [string]$FirmwarePath = '',
    [string]$ComPort = '',
    [string]$Language = ''
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}
try { & "$env:SystemRoot\System32\chcp.com" 65001 | Out-Null } catch {}
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch {}
$OutputEncoding = [System.Text.Encoding]::UTF8
try { $Host.UI.RawUI.WindowTitle = 'PS5 Remote ESP32 - NON-COMMERCIAL USE ONLY - no money-making or donations' } catch {}

$script:Repo        = 'cosmicflow2512/ps5-remote-esp32'
$script:ReleaseBin  = "https://github.com/$($script:Repo)/releases/latest/download/ps5-remote-factory.bin"
$script:SetupUrl    = 'http://192.168.4.1'
$script:Py          = $null
$script:EspPort     = ''
$script:Token       = ''
$script:ChatId      = ''
$script:BotUser     = ''
$script:UiPass      = ''
$script:ApSsid      = ''
$script:OldSsid     = ''
$script:OldProfile  = ''
$script:ApConnected = $false

# ------------------------------------------------------------------ language

$script:Lang = 'vi'

$script:Strings = @{
    vi = @{
        # shared
        ask_retry            = 'Thử lại?'
        # helper prompts
        ask_mac_bad          = 'Sai định dạng. Ví dụ đúng: AA:BB:CC:DD:EE:FF'
        pause_default        = 'Nhấn Enter để tiếp tục...'
        # python
        py_no_winget         = 'Không tìm thấy Python và không có winget.'
        py_manual_1          = 'Tải Python 3.12 tại https://www.python.org/downloads/windows/'
        py_manual_2          = 'Khi cài nhớ tích "Add python.exe to PATH", sau đó chạy lại setup_esp32.bat.'
        py_missing           = 'Chưa có Python trên máy.'
        py_ask_install       = 'Cài Python 3.12 tự động bằng winget? (cần Internet)'
        py_installing        = 'Đang cài Python 3.12 (có thể mất 1-2 phút)...'
        py_winget_err        = 'winget báo lỗi: {0}'
        py_install_failed    = 'Cài Python chưa xong hoặc chưa có trên PATH.'
        py_install_hint      = 'Đóng cửa sổ này, mở lại setup_esp32.bat. Nếu vẫn lỗi hãy cài Python thủ công từ python.org.'
        # pip modules
        pkg_missing          = "Thiếu gói Python '{0}'."
        pkg_ask_install      = "Cài '{0}' tự động bằng pip? (cần Internet)"
        pkg_enable_pip       = 'Đang bật pip (ensurepip)...'
        pkg_installing       = 'Đang cài {0} (lần đầu, có thể mất 1-2 phút)...'
        pkg_retry_nouser     = 'Thử cài không dùng --user...'
        pkg_install_failed   = 'Không cài được {0}. Lệnh thủ công: "{1}" -m pip install {0}'
        pkg_installed        = 'Đã cài {0}.'
        # MAC reader
        mac_reader_missing   = 'Không tìm thấy {0} - sẽ nhập MAC thủ công.'
        hid_label            = 'hidapi (đọc tay cầm qua USB)'
        pad_not_read         = 'Chưa đọc được tay cầm.'
        pad_retry            = "Cắm DualSense bằng cáp USB data rồi nhấn Enter để thử lại (gõ 'm' để nhập tay)"
        # telegram
        tg_title             = 'Tạo bot Telegram (chỉ làm 1 lần):'
        tg_h1                = '1. Mở Telegram, tìm @BotFather và bấm Start.'
        tg_h2                = '2. Gửi /newbot, đặt tên hiển thị và tên user (kết thúc bằng "bot", vd: my_ps5_bot).'
        tg_h3                = '3. BotFather trả về một token dạng 123456789:AAE... - copy toàn bộ token đó.'
        tg_ask_token         = 'Dán Bot Token vào đây'
        tg_no_token          = 'Chưa nhập token.'
        tg_bad_token         = 'Token trông không đúng (dạng 123456789:AAE...). Kiểm tra lại giúp.'
        tg_net_fail          = 'Không gọi được Telegram: {0}'
        tg_net_hint          = 'Kiểm tra kết nối Internet của máy tính.'
        ask_token_again      = 'Nhập lại token?'
        tg_rejected          = 'Telegram từ chối token: {0}'
        tg_verified          = 'Đã xác thực bot @{0}'
        tg_open              = 'Mở Telegram, tìm @{0} (hoặc bấm https://t.me/{0})'
        tg_press_start       = 'và bấm nút Start / gửi tin nhắn "/start".'
        tg_waiting           = 'Đang chờ tin nhắn từ bạn... (tối đa 3 phút, Ctrl+C để dừng)'
        tg_spinner           = '  {0} đang chờ tin nhắn...   '
        step_tg              = 'Bước 4/7 - Telegram Bot'
        tg_timeout           = 'Hết thời gian chờ tin nhắn từ bot.'
        tg_timeout_hint      = 'Bạn có thể lấy chat ID bằng cách nhắn /start cho @userinfobot trên Telegram.'
        tg_manual_chat       = "Nhập chat ID thủ công (hoặc Enter để thử chờ lại, 'q' để thoát)"
        tg_chat_id           = 'Chat ID: {0}'
        tg_confirm_msg       = 'PS5 Remote: đã kết nối bot @{0}. Hoàn tất cài đặt trên máy tính rồi gửi /wake để đánh thức PS5. Gửi /help để xem lệnh.'
        tg_confirm_sent      = 'Đã gửi tin nhắn xác nhận vào Telegram của bạn.'
        tg_confirm_fail      = 'Chưa gửi được tin nhắn xác nhận (không nghiêm trọng, sẽ thử lại sau).'
        # firmware
        fw_using             = 'Dùng firmware: {0}'
        fw_not_found         = 'Không tìm thấy ps5-remote-factory.bin cạnh script.'
        fw_ask_path          = 'Dán đường dẫn tới ps5-remote-factory.bin (Enter = tải bản mới nhất từ GitHub)'
        fw_too_small         = 'File quá nhỏ, có vẻ không phải firmware.'
        fw_no_file           = 'Không tìm thấy file đó.'
        fw_downloading       = 'Đang tải firmware từ GitHub releases...'
        fw_downloaded        = 'Đã tải: {0}'
        fw_invalid           = 'File tải về không hợp lệ.'
        fw_download_failed   = 'Tải thất bại: {0}'
        # serial port
        com_none             = 'Chưa thấy cổng COM nào (ESP32 chưa cắm hoặc thiếu driver CH340/CP210x).'
        com_none_hint1       = 'Cắm ESP32 bằng cáp USB data, đợi 3 giây rồi thử lại.'
        com_none_hint2       = 'Nếu Device Manager có "USB Serial" màu vàng: cài driver CH340 (CH341SER.EXE).'
        com_scan_prompt      = "Nhấn Enter để quét lại, gõ tên cổng (vd COM3), hoặc 'q' để thoát"
        com_bad_name         = 'Tên cổng không hợp lệ.'
        com_found            = 'Tìm thấy cổng {0} - {1}'
        com_use              = 'Dùng cổng này?'
        com_list             = 'Các cổng COM tìm thấy:'
        com_pick             = 'Chọn số (Enter = cổng đầu tiên)'
        com_bad_choice       = 'Lựa chọn không hợp lệ.'
        # esptool
        esptool_fail         = 'Không chạy được esptool.'
        flash_progress       = 'Đang nạp firmware vào {0} (lần {1}/3)...'
        flash_hint           = 'Nếu kẹt ở "Connecting...": giữ nút BOOT trên mạch, bấm nhả nút EN, rồi thả BOOT.'
        flash_exit_code      = 'esptool thoát với mã lỗi {0}.'
        flash_retry          = 'Thử nạp lại?'
        # setup access point
        wifi_restore         = 'Đang đưa máy tính trở lại Wi-Fi cũ: {0}'
        ap_waiting           = 'Đang chờ ESP32 phát Wi-Fi cấu hình "PS5-Remote-XXXX"...'
        ap_scanning          = '  Đang quét... ({0}s)   '
        ap_found             = 'Tìm thấy Wi-Fi cấu hình: {0}'
        ap_connecting_auto   = 'Tự động kết nối máy tính vào Wi-Fi này trong giây lát...'
        ap_connected         = 'Đã kết nối vào ESP32.'
        ap_connecting        = '  Đang kết nối vào ESP32... ({0}s)   '
        ap_auto_failed       = 'Tự động kết nối chưa thành công.'
        ap_no_wifi           = 'Máy tính này không có card Wi-Fi (hoặc driver Wi-Fi chưa hoạt động).'
        ap_no_wifi_hint      = 'ESP32 chỉ cấu hình được qua Wi-Fi. Hãy dùng laptop có Wi-Fi, hoặc cắm USB Wi-Fi.'
        ap_not_found         = 'Không quét thấy Wi-Fi PS5-Remote-XXXX.'
        ap_not_found_hint    = 'ESP32 có thể chưa khởi động xong. Đợi vài giây, hoặc rút ra cắm lại / bấm nút EN trên mạch.'
        ap_manual            = 'Trên máy tính này, bấm biểu tượng Wi-Fi (góc phải dưới) và chọn mạng: {0} (không mật khẩu).'
        ap_manual_check      = 'Đã kết nối vào {0}? Nhấn Enter để kiểm tra (lần {1}/10)'
        ap_unreachable       = 'Chưa truy cập được {0} - kiểm tra lại kết nối Wi-Fi.'
        # notice (non-commercial license)
        notice_title         = 'KHÔNG ĐƯỢC KIẾM TIỀN / DONATE DƯỚI MỌI HÌNH THỨC'
        notice_line          = 'LƯU Ý: Không được dùng mã nguồn này để kiếm tiền hoặc kêu gọi donate dưới mọi hình thức.'
        # banner
        banner_title         = '   PS5 Remote ESP32 - Cài đặt tự động (Wi-Fi + Telegram Bot)   '
        banner_prepare       = 'Bạn cần chuẩn bị:'
        banner_1             = '1. Tay cầm DualSense (đã từng kết nối với PS5) + cáp USB data'
        banner_2             = '2. Mạch ESP32 (WROOM-32/WROVER, 4MB) + cáp USB data'
        banner_3             = '3. Tên + mật khẩu Wi-Fi 2.4 GHz'
        banner_4             = '4. Bot token từ @BotFather (hướng dẫn ở bước 4)'
        banner_start         = 'Nhấn Enter để bắt đầu...'
        # step 1
        step_prereq          = 'Bước 1/7 - Kiểm tra Python và công cụ'
        no_python            = 'Không có Python. Không thể tiếp tục.'
        python_path          = 'Python: {0}'
        esptool_label        = 'esptool (nạp firmware ESP32)'
        # step 2
        step_addr            = 'Bước 2/7 - Đọc địa chỉ Bluetooth của tay cầm và PS5'
        addr_plug            = 'Cắm tay cầm DualSense vào máy tính bằng cáp USB data.'
        addr_plug_hint       = 'Tay cầm phải đã từng kết nối với PS5 (để PS5 lưu địa chỉ của nó).'
        addr_ask             = 'Cắm xong thì nhấn Enter để đọc tự động (gõ m để nhập tay)'
        addr_default_pad     = 'Tay cầm'
        addr_pad_found       = '{0} - controller_mac: {1}'
        addr_ps5_found       = 'PS5 - console_mac: {0}'
        addr_correct         = 'Hai địa chỉ này đúng?'
        addr_no_console      = 'Đọc được địa chỉ tay cầm nhưng chưa có địa chỉ PS5.'
        addr_no_console_hint = 'Cách sửa: nối tay cầm với PS5 bằng cáp USB, bật PS5, rút ra rồi cắm lại vào máy tính.'
        addr_use_pad_ask     = 'Dùng controller_mac {0} và nhập console_mac tay?'
        addr_ask_ps5         = 'Địa chỉ Bluetooth của PS5 (console_mac, dạng AA:BB:CC:DD:EE:FF)'
        addr_manual          = 'Nhập tay địa chỉ MAC (có thể xem trong ứng dụng router hoặc trang cài đặt PS5).'
        addr_ask_pad         = 'Địa chỉ Bluetooth tay cầm DualSense (controller_mac)'
        # step 3
        step_wifi            = 'Bước 3/7 - Wi-Fi nhà bạn (2.4 GHz)'
        wifi_24_hint         = 'ESP32 chỉ dùng Wi-Fi 2.4 GHz (không thấy mạng 5 GHz).'
        wifi_ssid            = 'Tên Wi-Fi (SSID)'
        wifi_ssid_bad        = 'SSID phải từ 1 đến 32 ký tự.'
        wifi_pass            = 'Mật khẩu Wi-Fi (Enter nếu Wi-Fi không mật khẩu)'
        wifi_pass_long       = 'Mật khẩu Wi-Fi tối đa 63 ký tự.'
        wifi_pass_short      = 'Mật khẩu WPA thường có ít nhất 8 ký tự.'
        wifi_pass_use        = 'Vẫn dùng mật khẩu này?'
        wifi_saved           = 'Wi-Fi: {0}'
        # step 5
        step_extras          = 'Bước 5/7 - Tùy chọn (có thể bỏ qua - nhấn Enter)'
        extras_ip            = 'IP của PS5 (vd 192.168.1.50 - Enter để dùng thời gian chờ cố định)'
        extras_ip_bad        = 'Địa chỉ IPv4 không hợp lệ.'
        extras_jb            = 'Cổng jailbreak (Enter = 0: PS5 không jailbreak / bản gốc)'
        extras_jb_bad        = 'Cổng phải từ 0 đến 65535.'
        extras_uipass        = 'Mật khẩu Web UI (Enter để bỏ qua)'
        extras_uipass_long   = 'Mật khẩu Web UI tối đa 32 ký tự.'
        extras_uipass_ascii  = 'Mật khẩu Web UI chỉ dùng ký tự ASCII (không dấu).'
        extras_uipass_again  = 'Nhập lại mật khẩu Web UI'
        extras_uipass_mismatch = 'Hai lần nhập không khớp.'
        # step 6
        step_flash           = 'Bước 6/7 - Nạp firmware vào ESP32'
        flash_no_fw          = 'Không có firmware.'
        flash_note           = 'LƯU Ý: bước này xóa toàn bộ cấu hình cũ trên ESP32 (nếu có) để vào chế độ cài đặt.'
        flash_plug           = 'Cắm mạch ESP32 vào máy tính bằng cáp USB data, rồi nhấn Enter...'
        flash_no_port        = 'Không chọn được cổng COM.'
        flash_start          = 'Bắt đầu nạp firmware (3-10 giây)...'
        flash_failed         = 'Nạp firmware thất bại.'
        flash_ok             = 'Nạp firmware thành công!'
        # step 7
        step_config          = 'Bước 7/7 - Cấu hình Wi-Fi và Telegram cho ESP32'
        config_restart       = 'ESP32 sẽ khởi động lại và phát Wi-Fi cấu hình "PS5-Remote-XXXX".'
        config_start         = 'Nhấn Enter để bắt đầu tìm ESP32...'
        config_no_ap         = 'Không kết nối được vào chế độ cài đặt của ESP32.'
        config_no_ap_hint    = 'Rút ESP32 ra cắm lại (hoặc bấm nút EN) rồi chạy lại setup_esp32.bat.'
        config_not_ready     = 'Web server cấu hình chưa sẵn sàng.'
        config_writing       = 'Đang ghi cấu hình (MAC, Telegram, tùy chọn)...'
        config_write_fail    = 'Không ghi được cấu hình: {0}'
        config_saved         = 'Đã lưu cấu hình.'
        config_sending_wifi  = 'Đang gửi thông tin Wi-Fi "{0}" và khởi động lại ESP32...'
        config_wifi_fail     = 'Không gửi được Wi-Fi: {0}'
        config_wifi_ok       = 'ESP32 đã nhận Wi-Fi và đang khởi động lại.'
        # summary
        done_title           = '                    HOÀN TẤT CÀI ĐẶT!                         '
        sum_bot              = 'Bot Telegram : @{0}'
        sum_chat             = 'Chat ID      : {0}'
        sum_pad              = 'Tay cầm MAC  : {0}'
        sum_ps5              = 'PS5 MAC      : {0}'
        sum_ip               = 'PS5 IP       : {0}'
        sum_todo             = 'Việc cần làm bây giờ:'
        sum_1                = '1. Rút cáp USB khỏi ESP32 và cấp nguồn cho ESP32 (cổng USB nguồn hoặc sạc 5V).'
        sum_2                = '2. Đợi ~20 giây để ESP32 bắt Wi-Fi và bot Telegram kết nối.'
        sum_3                = '3. Tắt hẳn tay cầm DualSense (để xa PS5) và đưa PS5 về chế độ nghỉ/nguồn chờ.'
        sum_4                = '4. Mở Telegram, vào bot @{0} và gửi: /wake'
        sum_5                = '5. Kiểm tra trạng thái bằng: /status   -   xem lệnh khác: /help'
        sum_web              = 'Web UI: mở trình duyệt và nhập địa chỉ IP của ESP32 (xem trong ứng dụng router).'
        sum_web_pass         = 'Web UI có mật khẩu bạn đã đặt ở bước 5.'
        sum_test_ask         = 'Gửi tin nhắn thử qua bot sau khi ESP32 khởi động (~20 giây)?'
        sum_test_wait        = 'Đợi 20 giây cho ESP32 khởi động...'
        sum_test_msg         = 'PS5 Remote đã khởi động. Gửi /status để xem trạng thái, hoặc /wake để đánh thức PS5.'
        sum_test_ok          = 'Đã gửi tin nhắn thử. Kiểm tra Telegram!'
        sum_test_fail        = 'Chưa gửi được tin nhắn thử (ESP32 có thể cần thêm thời gian).'
        press_close          = 'Nhấn Enter để đóng...'
        # main errors
        main_no_tools         = 'Thiếu công cụ cần thiết.'
        main_no_mac           = 'Chưa có địa chỉ MAC.'
        main_no_tg            = 'Chưa cấu hình được Telegram.'
        main_flash_fail       = 'Nạp firmware thất bại.'
        main_config_fail      = 'Cấu hình ESP32 thất bại.'
        main_stopped          = 'Đã dừng: {0}'
    }
    en = @{
        # shared
        ask_retry            = 'Try again?'
        # helper prompts
        ask_mac_bad          = 'Wrong format. Example: AA:BB:CC:DD:EE:FF'
        pause_default        = 'Press Enter to continue...'
        # python
        py_no_winget         = 'Python was not found and winget is not available.'
        py_manual_1          = 'Download Python 3.12 from https://www.python.org/downloads/windows/'
        py_manual_2          = 'During setup, tick "Add python.exe to PATH", then run setup_esp32.bat again.'
        py_missing           = 'Python is not installed on this PC.'
        py_ask_install       = 'Install Python 3.12 automatically with winget? (needs Internet)'
        py_installing        = 'Installing Python 3.12 (may take 1-2 minutes)...'
        py_winget_err        = 'winget reported an error: {0}'
        py_install_failed    = 'Python installation did not finish or is not on PATH yet.'
        py_install_hint      = 'Close this window and run setup_esp32.bat again. If it still fails, install Python manually from python.org.'
        # pip modules
        pkg_missing          = "Python package '{0}' is missing."
        pkg_ask_install      = "Install '{0}' automatically with pip? (needs Internet)"
        pkg_enable_pip       = 'Enabling pip (ensurepip)...'
        pkg_installing       = 'Installing {0} (first time, may take 1-2 minutes)...'
        pkg_retry_nouser     = 'Retrying without --user...'
        pkg_install_failed   = 'Could not install {0}. Manual command: "{1}" -m pip install {0}'
        pkg_installed        = 'Installed {0}.'
        # MAC reader
        mac_reader_missing   = '{0} not found - the MAC addresses will be entered manually.'
        hid_label            = 'hidapi (reads the controller over USB)'
        pad_not_read         = 'Could not read the controller.'
        pad_retry            = "Plug in the DualSense with a USB data cable, then press Enter to retry (type 'm' for manual entry)"
        # telegram
        tg_title             = 'Create a Telegram bot (only once):'
        tg_h1                = '1. Open Telegram, find @BotFather and press Start.'
        tg_h2                = '2. Send /newbot, choose a display name and a username (must end with "bot", e.g. my_ps5_bot).'
        tg_h3                = '3. BotFather replies with a token like 123456789:AAE... - copy the whole token.'
        tg_ask_token         = 'Paste the Bot Token here'
        tg_no_token          = 'No token entered.'
        tg_bad_token         = 'The token does not look right (expected 123456789:AAE...). Please check it.'
        tg_net_fail          = 'Could not reach Telegram: {0}'
        tg_net_hint          = 'Check the Internet connection of this PC.'
        ask_token_again      = 'Enter the token again?'
        tg_rejected          = 'Telegram rejected the token: {0}'
        tg_verified          = 'Bot verified: @{0}'
        tg_open              = 'Open Telegram, find @{0} (or open https://t.me/{0})'
        tg_press_start       = 'and press Start / send the message "/start".'
        tg_waiting           = 'Waiting for your message... (up to 3 minutes, Ctrl+C to stop)'
        tg_spinner           = '  {0} waiting for a message...   '
        step_tg              = 'Step 4/7 - Telegram Bot'
        tg_timeout           = 'Timed out waiting for a message to the bot.'
        tg_timeout_hint      = 'You can get your chat ID by sending /start to @userinfobot on Telegram.'
        tg_manual_chat       = "Enter the chat ID manually (or Enter to wait again, 'q' to quit)"
        tg_chat_id           = 'Chat ID: {0}'
        tg_confirm_msg       = 'PS5 Remote: connected to bot @{0}. Finish the setup on your PC, then send /wake to turn on the PS5. Send /help for commands.'
        tg_confirm_sent      = 'Confirmation message sent to your Telegram.'
        tg_confirm_fail      = 'Could not send the confirmation message (not critical, it will be retried later).'
        # firmware
        fw_using             = 'Using firmware: {0}'
        fw_not_found         = 'ps5-remote-factory.bin was not found next to the script.'
        fw_ask_path          = 'Paste the path to ps5-remote-factory.bin (Enter = download the latest from GitHub)'
        fw_too_small         = 'The file is too small to be firmware.'
        fw_no_file           = 'File not found.'
        fw_downloading       = 'Downloading firmware from GitHub releases...'
        fw_downloaded        = 'Downloaded: {0}'
        fw_invalid           = 'The downloaded file is not valid.'
        fw_download_failed   = 'Download failed: {0}'
        # serial port
        com_none             = 'No COM port found (ESP32 not plugged in or CH340/CP210x driver missing).'
        com_none_hint1       = 'Plug in the ESP32 with a USB data cable, wait 3 seconds and try again.'
        com_none_hint2       = 'If Device Manager shows "USB Serial" with a yellow mark: install the CH340 driver (CH341SER.EXE).'
        com_scan_prompt      = "Press Enter to scan again, type a port name (e.g. COM3), or 'q' to quit"
        com_bad_name         = 'Invalid port name.'
        com_found            = 'Found port {0} - {1}'
        com_use              = 'Use this port?'
        com_list             = 'COM ports found:'
        com_pick             = 'Choose a number (Enter = first port)'
        com_bad_choice       = 'Invalid choice.'
        # esptool
        esptool_fail         = 'Could not run esptool.'
        flash_progress       = 'Flashing firmware to {0} (attempt {1}/3)...'
        flash_hint           = 'If it sticks at "Connecting...": hold the BOOT button, press and release EN, then release BOOT.'
        flash_exit_code      = 'esptool exited with code {0}.'
        flash_retry          = 'Try flashing again?'
        # setup access point
        wifi_restore         = 'Switching the PC back to the old Wi-Fi: {0}'
        ap_waiting           = 'Waiting for the ESP32 to broadcast its setup Wi-Fi "PS5-Remote-XXXX"...'
        ap_scanning          = '  Scanning... ({0}s)   '
        ap_found             = 'Found setup Wi-Fi: {0}'
        ap_connecting_auto   = 'Connecting this PC to that Wi-Fi automatically...'
        ap_connected         = 'Connected to the ESP32.'
        ap_connecting        = '  Connecting to the ESP32... ({0}s)   '
        ap_auto_failed       = 'Automatic connection did not work.'
        ap_no_wifi           = 'This PC has no Wi-Fi adapter (or the Wi-Fi driver is not working).'
        ap_no_wifi_hint      = 'The ESP32 can only be configured over Wi-Fi. Use a laptop with Wi-Fi, or plug in a USB Wi-Fi adapter.'
        ap_not_found         = 'Setup Wi-Fi PS5-Remote-XXXX was not found.'
        ap_not_found_hint    = 'The ESP32 may still be starting. Wait a few seconds, or unplug/replug it / press the EN button.'
        ap_manual            = 'On this PC, click the Wi-Fi icon (bottom right) and connect to: {0} (no password).'
        ap_manual_check      = 'Connected to {0}? Press Enter to check (attempt {1}/10)'
        ap_unreachable       = 'Cannot reach {0} yet - check the Wi-Fi connection.'
        # notice (non-commercial license)
        notice_title         = 'NON-COMMERCIAL USE ONLY - NO MONEY-MAKING OR DONATIONS'
        notice_line          = 'NOTICE: This source code may not be used to make money or to ask for donations in any form.'
        # banner
        banner_title         = '   PS5 Remote ESP32 - Automatic setup (Wi-Fi + Telegram Bot)   '
        banner_prepare       = 'Have these ready:'
        banner_1             = '1. A DualSense controller (previously paired with the PS5) + USB data cable'
        banner_2             = '2. An ESP32 board (WROOM-32/WROVER, 4MB) + USB data cable'
        banner_3             = '3. Your 2.4 GHz Wi-Fi name + password'
        banner_4             = '4. A bot token from @BotFather (explained in step 4)'
        banner_start         = 'Press Enter to start...'
        # step 1
        step_prereq          = 'Step 1/7 - Checking Python and tools'
        no_python            = 'Python is missing. Cannot continue.'
        python_path          = 'Python: {0}'
        esptool_label        = 'esptool (flashes the ESP32 firmware)'
        # step 2
        step_addr            = 'Step 2/7 - Reading the Bluetooth addresses of the controller and PS5'
        addr_plug            = 'Plug the DualSense controller into this PC with a USB data cable.'
        addr_plug_hint       = 'The controller must have been paired with the PS5 before (so the PS5 has stored its address).'
        addr_ask             = 'When plugged in, press Enter to read automatically (type m for manual entry)'
        addr_default_pad     = 'Controller'
        addr_pad_found       = '{0} - controller_mac: {1}'
        addr_ps5_found       = 'PS5 - console_mac: {0}'
        addr_correct         = 'Are these two addresses correct?'
        addr_no_console      = 'Read the controller address, but the PS5 address is missing.'
        addr_no_console_hint = 'How to fix: connect the controller to the PS5 with a USB cable, turn the PS5 on, unplug it and plug it back into the PC.'
        addr_use_pad_ask     = 'Use controller_mac {0} and enter console_mac manually?'
        addr_ask_ps5         = 'Bluetooth address of the PS5 (console_mac, format AA:BB:CC:DD:EE:FF)'
        addr_manual          = 'Enter the MAC addresses manually (you can find them in your router app or the PS5 settings pages).'
        addr_ask_pad         = 'Bluetooth address of the DualSense controller (controller_mac)'
        # step 3
        step_wifi            = 'Step 3/7 - Your home Wi-Fi (2.4 GHz)'
        wifi_24_hint         = 'The ESP32 only uses 2.4 GHz Wi-Fi (5 GHz networks are not visible).'
        wifi_ssid            = 'Wi-Fi name (SSID)'
        wifi_ssid_bad        = 'SSID must be 1 to 32 characters.'
        wifi_pass            = 'Wi-Fi password (Enter if the Wi-Fi has no password)'
        wifi_pass_long       = 'Wi-Fi password can be at most 63 characters.'
        wifi_pass_short      = 'A WPA password usually has at least 8 characters.'
        wifi_pass_use        = 'Use this password anyway?'
        wifi_saved           = 'Wi-Fi: {0}'
        # step 5
        step_extras          = 'Step 5/7 - Optional settings (you can skip with Enter)'
        extras_ip            = 'PS5 IP address (e.g. 192.168.1.50 - Enter to use fixed timeouts)'
        extras_ip_bad        = 'Invalid IPv4 address.'
        extras_jb            = 'Jailbreak port (Enter = 0: stock / non-jailbroken PS5)'
        extras_jb_bad        = 'Port must be between 0 and 65535.'
        extras_uipass        = 'Web UI password (Enter to skip)'
        extras_uipass_long   = 'Web UI password can be at most 32 characters.'
        extras_uipass_ascii  = 'Web UI password must use ASCII characters only.'
        extras_uipass_again  = 'Repeat the Web UI password'
        extras_uipass_mismatch = 'The two entries do not match.'
        # step 6
        step_flash           = 'Step 6/7 - Flashing the firmware onto the ESP32'
        flash_no_fw          = 'No firmware available.'
        flash_note           = 'NOTE: this step erases all old settings on the ESP32 (if any) to enter setup mode.'
        flash_plug           = 'Plug the ESP32 board into this PC with a USB data cable, then press Enter...'
        flash_no_port        = 'No COM port selected.'
        flash_start          = 'Flashing firmware (3-10 seconds)...'
        flash_failed         = 'Flashing the firmware failed.'
        flash_ok             = 'Firmware flashed successfully!'
        # step 7
        step_config          = 'Step 7/7 - Configuring Wi-Fi and Telegram on the ESP32'
        config_restart       = 'The ESP32 will restart and broadcast its setup Wi-Fi "PS5-Remote-XXXX".'
        config_start         = 'Press Enter to start looking for the ESP32...'
        config_no_ap         = 'Could not connect to the ESP32 setup mode.'
        config_no_ap_hint    = 'Unplug and replug the ESP32 (or press the EN button), then run setup_esp32.bat again.'
        config_not_ready     = 'The configuration web server is not ready.'
        config_writing       = 'Writing settings (MAC, Telegram, options)...'
        config_write_fail    = 'Could not write settings: {0}'
        config_saved         = 'Settings saved.'
        config_sending_wifi  = 'Sending Wi-Fi details "{0}" and restarting the ESP32...'
        config_wifi_fail     = 'Could not send Wi-Fi details: {0}'
        config_wifi_ok       = 'The ESP32 received the Wi-Fi details and is restarting.'
        # summary
        done_title           = '                     SETUP COMPLETE!                          '
        sum_bot              = 'Telegram bot  : @{0}'
        sum_chat             = 'Chat ID       : {0}'
        sum_pad              = 'Controller MAC: {0}'
        sum_ps5              = 'PS5 MAC       : {0}'
        sum_ip               = 'PS5 IP        : {0}'
        sum_todo             = 'What to do now:'
        sum_1                = '1. Unplug the USB cable from the ESP32 and power it (USB power port or 5V charger).'
        sum_2                = '2. Wait ~20 seconds for the ESP32 to join Wi-Fi and connect the Telegram bot.'
        sum_3                = '3. Turn the DualSense fully off (keep it away from the PS5) and put the PS5 in rest mode.'
        sum_4                = '4. Open Telegram, go to bot @{0} and send: /wake'
        sum_5                = '5. Check status with: /status   -   other commands: /help'
        sum_web              = 'Web UI: open a browser and enter the ESP32 IP address (see your router app).'
        sum_web_pass         = 'The Web UI uses the password you set in step 5.'
        sum_test_ask         = 'Send a test message through the bot after the ESP32 starts (~20 seconds)?'
        sum_test_wait        = 'Waiting 20 seconds for the ESP32 to start...'
        sum_test_msg         = 'PS5 Remote has started. Send /status to check the state, or /wake to turn on the PS5.'
        sum_test_ok          = 'Test message sent. Check Telegram!'
        sum_test_fail        = 'Could not send the test message (the ESP32 may need more time).'
        press_close          = 'Press Enter to close...'
        # main errors
        main_no_tools         = 'Required tools are missing.'
        main_no_mac           = 'No MAC address available.'
        main_no_tg            = 'Telegram is not configured.'
        main_flash_fail       = 'Firmware flashing failed.'
        main_config_fail      = 'Configuring the ESP32 failed.'
        main_stopped          = 'Stopped: {0}'
    }
}

function T([string]$key) {
    $table = $script:Strings[$script:Lang]
    if ($null -ne $table -and $table.ContainsKey($key)) { return [string]$table[$key] }
    $fallback = $script:Strings['vi']
    if ($fallback.ContainsKey($key)) { return [string]$fallback[$key] }
    return $key
}

function Select-Language {
    if ($Language) {
        $l = ([string]$Language).Trim().ToLowerInvariant()
        if ($l -eq 'en' -or $l -eq 'english') { $script:Lang = 'en'; return }
        if ($l -eq 'vi' -or $l -eq 'vn' -or $l -eq 'vietnamese') { $script:Lang = 'vi'; return }
    }
    while ($true) {
        try {
            Write-Host ''
            Write-Host '==============================================================' -ForegroundColor Yellow
            Write-Host '  KHÔNG ĐƯỢC KIẾM TIỀN / DONATE DƯỚI MỌI HÌNH THỨC' -ForegroundColor Yellow
            Write-Host '  NON-COMMERCIAL USE ONLY - NO MONEY-MAKING OR DONATIONS' -ForegroundColor Yellow
            Write-Host '==============================================================' -ForegroundColor Yellow
            Write-Host ''
            Write-Host '           PS5 Remote ESP32 - Setup / Cài đặt tự động          ' -ForegroundColor Cyan
            Write-Host ''
            Write-Host '  Chọn ngôn ngữ / Choose language:'
            Write-Host '    [1] Tiếng Việt'
            Write-Host '    [2] English'
            Write-Host ''
            $c = Read-Host '  Nhập 1 hoặc 2 (Enter = 1) / Type 1 or 2 (Enter = 1)'
        } catch {
            # no console to read from (non-interactive run): keep Vietnamese
            $script:Lang = 'vi'
            return
        }
        $c = ([string]$c).Trim().ToLowerInvariant()
        if ($c -eq '2' -or $c -eq 'en' -or $c -eq 'english') { $script:Lang = 'en'; return }
        if ($c -eq '' -or $c -eq '1' -or $c -eq 'vi' -or $c -eq 'vn' -or $c -eq 'vietnamese') { $script:Lang = 'vi'; return }
    }
}

# --------------------------------------------------------------------- output

function Write-Step([string]$text) {
    Write-Host ''
    Write-Host ('  ' + (T 'notice_line')) -ForegroundColor Yellow
    Write-Host ("== " + $text + " ==") -ForegroundColor Cyan
}
function Write-Info([string]$text) { Write-Host ("  " + $text) }
function Write-Ok([string]$text)   { Write-Host ("  [OK] " + $text) -ForegroundColor Green }
function Write-Warn2([string]$text){ Write-Host ("  [!] " + $text) -ForegroundColor Yellow }
function Write-Err([string]$text)  { Write-Host ("  [X] " + $text) -ForegroundColor Red }
function Write-Hint([string]$text) { Write-Host ("      " + $text) -ForegroundColor DarkGray }

function Pause-Any([string]$prompt = '') {
    if (-not $prompt) { $prompt = T 'pause_default' }
    [void](Read-Host ("  " + $prompt))
}

function Ask-Line([string]$prompt) {
    $v = Read-Host ("  " + $prompt)
    if ($null -eq $v) { return '' }
    return ([string]$v).Trim()
}

function Ask-YesNo([string]$prompt, [bool]$defaultYes = $true) {
    if ($script:Lang -eq 'en') {
        $hint = if ($defaultYes) { '[Y/n]' } else { '[y/N]' }
    } else {
        $hint = if ($defaultYes) { '[C/k]' } else { '[c/K]' }
    }
    while ($true) {
        $a = (Ask-Line ($prompt + " " + $hint)).ToLowerInvariant()
        if ($a -eq '') { return $defaultYes }
        if ($a -eq 'c' -or $a -eq 'co' -or $a -eq 'y' -or $a -eq 'yes') { return $true }
        if ($a -eq 'k' -or $a -eq 'khong' -or $a -eq 'n' -or $a -eq 'no') { return $false }
    }
}

function Test-Mac([string]$mac) {
    return ($mac -match '^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$')
}
function Test-Ipv4([string]$ip) {
    $addr = $null
    if (-not [System.Net.IPAddress]::TryParse($ip, [ref]$addr)) { return $false }
    return ($addr.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork)
}

function Ask-Mac([string]$label, [bool]$optional = $false) {
    while ($true) {
        $v = (Ask-Line $label).ToUpperInvariant()
        if ($v -eq '' -and $optional) { return '' }
        if (Test-Mac $v) { return $v }
        Write-Warn2 (T 'ask_mac_bad')
    }
}

# --------------------------------------------------------------------- python

function Test-PythonExe([string]$exe) {
    if (-not $exe -or -not (Test-Path -LiteralPath $exe)) { return $null }
    try {
        $out = & $exe -c "import sys; print('%d.%d' % sys.version_info[:2])" 2>$null
        if ($LASTEXITCODE -ne 0) { return $null }
        $ver = [version](([string]($out | Select-Object -First 1)).Trim())
        if ($ver.Major -lt 3 -or ($ver.Major -eq 3 -and $ver.Minor -lt 8)) { return $null }
        return $ver
    } catch {
        return $null
    }
}

function Find-Python {
    # 1) py launcher
    $py = Get-Command py.exe -ErrorAction SilentlyContinue
    if ($py) {
        try {
            $exe = & $py.Source -3 -c "import sys; print(sys.executable)" 2>$null
            if ($LASTEXITCODE -eq 0 -and $exe) {
                $exe = ([string]($exe | Select-Object -First 1)).Trim()
                if (Test-PythonExe $exe) { return $exe }
            }
        } catch {}
    }
    # 2) python / python3 on PATH
    foreach ($name in @('python.exe', 'python3.exe')) {
        $c = Get-Command $name -ErrorAction SilentlyContinue
        if ($c -and (Test-PythonExe $c.Source)) { return $c.Source }
    }
    # 3) common install folders (a fresh winget/python.org install may not be on PATH yet)
    $patterns = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python3*\python.exe'),
        (Join-Path $env:ProgramFiles 'Python3*\python.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Python3*\python.exe')
    )
    foreach ($pat in $patterns) {
        foreach ($f in @(Get-ChildItem -Path $pat -ErrorAction SilentlyContinue | Sort-Object FullName -Descending)) {
            if (Test-PythonExe $f.FullName) { return $f.FullName }
        }
    }
    return $null
}

function Install-Python {
    $w = Get-Command winget.exe -ErrorAction SilentlyContinue
    if (-not $w) {
        Write-Err (T 'py_no_winget')
        Write-Hint (T 'py_manual_1')
        Write-Hint (T 'py_manual_2')
        return $null
    }
    Write-Warn2 (T 'py_missing')
    if (-not (Ask-YesNo (T 'py_ask_install') $true)) { return $null }
    Write-Info (T 'py_installing')
    try {
        & $w.Source install --id Python.Python.3.12 -e --source winget --accept-package-agreements --accept-source-agreements
    } catch {
        Write-Warn2 ((T 'py_winget_err') -f $_.Exception.Message)
    }
    $py = Find-Python
    if (-not $py) {
        Write-Err (T 'py_install_failed')
        Write-Hint (T 'py_install_hint')
    }
    return $py
}

function Capture-Py {
    param([string[]]$Arguments)
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & $script:Py @Arguments 2>&1
        $code = $LASTEXITCODE
    } catch {
        $out = @($_.Exception.Message)
        $code = 1
    } finally {
        $ErrorActionPreference = $old
    }
    return @{ Code = $code; Out = (($out | ForEach-Object { [string]$_ }) -join "`n") }
}

function Run-Py {
    param([string[]]$Arguments)
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $script:Py @Arguments
        $code = $LASTEXITCODE
    } catch {
        Write-Err $_.Exception.Message
        $code = 1
    } finally {
        $ErrorActionPreference = $old
    }
    return $code
}

function Ensure-PyModule {
    param([string]$ImportName, [string]$PipName, [string]$Label = '')
    if (-not $Label) { $Label = $PipName }
    $r = Capture-Py @('-c', ("import " + $ImportName))
    if ($r.Code -eq 0) { return $true }
    Write-Info ((T 'pkg_missing') -f $Label)
    if (-not (Ask-YesNo ((T 'pkg_ask_install') -f $PipName) $true)) { return $false }
    $p = Capture-Py @('-m', 'pip', '--version')
    if ($p.Code -ne 0) {
        Write-Info (T 'pkg_enable_pip')
        [void](Run-Py @('-m', 'ensurepip', '--upgrade'))
    }
    Write-Info ((T 'pkg_installing') -f $PipName)
    [void](Run-Py @('-m', 'pip', 'install', '--user', '--upgrade', $PipName))
    $r = Capture-Py @('-c', ("import " + $ImportName))
    if ($r.Code -ne 0) {
        Write-Info (T 'pkg_retry_nouser')
        [void](Run-Py @('-m', 'pip', 'install', '--upgrade', $PipName))
        $r = Capture-Py @('-c', ("import " + $ImportName))
    }
    if ($r.Code -ne 0) {
        Write-Err ((T 'pkg_install_failed') -f $PipName, $script:Py)
        return $false
    }
    Write-Ok ((T 'pkg_installed') -f $Label)
    return $true
}

# --------------------------------------------------------------- MAC reader

function Read-ControllerMacs {
    $reader = Join-Path $PSScriptRoot 'read_ds5_mac.py'
    if (-not (Test-Path -LiteralPath $reader)) {
        Write-Warn2 ((T 'mac_reader_missing') -f $reader)
        return $null
    }
    if (-not (Ensure-PyModule 'hid' 'hidapi' (T 'hid_label'))) { return $null }
    for ($try = 1; $try -le 3; $try++) {
        $r = Capture-Py @($reader, '--json')
        if ($r.Code -eq 0) {
            $line = @($r.Out -split "`r?`n" | Where-Object { $_ -match '^\s*\{' } | Select-Object -Last 1)
            if ($line.Count -gt 0) {
                try {
                    $o = $line[0] | ConvertFrom-Json
                    if (Test-Mac ([string]$o.controller_mac)) {
                        return @{
                            Controller = ([string]$o.controller_mac).ToUpperInvariant()
                            Console    = ([string]$o.console_mac).ToUpperInvariant()
                            Name       = [string]$o.controller_name
                        }
                    }
                } catch {}
            }
        }
        Write-Warn2 (T 'pad_not_read')
        if ($r.Out) {
            $msg = (@($r.Out -split "`r?`n" | Where-Object { $_.Trim() -ne '' }) -join ' | ')
            if ($msg) { Write-Hint $msg }
        }
        $go = Ask-Line (T 'pad_retry')
        if ($go.ToLowerInvariant() -eq 'm') { return $null }
    }
    return $null
}

# ------------------------------------------------------------------ telegram

function Invoke-Tg {
    param([string]$Method, [hashtable]$Query = @{}, [int]$TimeoutSec = 30, [switch]$Post)
    $url = 'https://api.telegram.org/bot' + $script:Token + '/' + $Method
    $qs = @()
    foreach ($k in $Query.Keys) {
        $qs += ([string]$k) + '=' + [uri]::EscapeDataString([string]$Query[$k])
    }
    $qstr = $qs -join '&'
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Stop'
    try {
        if ($Post) {
            $resp = Invoke-WebRequest -Uri $url -Method Post -Body $qstr -ContentType 'application/x-www-form-urlencoded' -UseBasicParsing -TimeoutSec $TimeoutSec
        } else {
            if ($qstr) { $url = $url + '?' + $qstr }
            $resp = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec $TimeoutSec
        }
        $obj = $resp.Content | ConvertFrom-Json
        return @{ Ok = $true; Data = $obj; Error = '' }
    } catch {
        $msg = $_.Exception.Message
        try {
            if ($_.Exception.Response) {
                $sr = New-Object System.IO.StreamReader($_.Exception.Response.GetResponseStream())
                $body = $sr.ReadToEnd(); $sr.Close()
                if ($body) {
                    $j = $body | ConvertFrom-Json
                    if ($j.description) { $msg = [string]$j.description }
                }
            }
        } catch {}
        return @{ Ok = $false; Data = $null; Error = $msg }
    } finally {
        $ErrorActionPreference = $old
    }
}

function Send-TgMessage {
    param([string]$ChatId, [string]$Text)
    $r = Invoke-Tg 'sendMessage' -Query @{ chat_id = $ChatId; text = $Text; disable_web_page_preview = 'true' } -TimeoutSec 20 -Post
    return ($r.Ok -and $r.Data -and $r.Data.ok)
}

function Connect-BotToken {
    while ($true) {
        Write-Host ''
        Write-Host ('  ' + (T 'tg_title')) -ForegroundColor White
        Write-Hint (T 'tg_h1')
        Write-Hint (T 'tg_h2')
        Write-Hint (T 'tg_h3')
        $t = Ask-Line (T 'tg_ask_token')
        if (-not $t) { Write-Warn2 (T 'tg_no_token'); continue }
        if ($t -notmatch '^\d{5,}:[A-Za-z0-9_-]{20,}$') {
            Write-Warn2 (T 'tg_bad_token')
            if (-not (Ask-YesNo (T 'ask_retry') $true)) { return $false }
            continue
        }
        $script:Token = $t
        $r = Invoke-Tg 'getMe' -TimeoutSec 20
        if (-not $r.Ok) {
            Write-Warn2 ((T 'tg_net_fail') -f $r.Error)
            Write-Hint (T 'tg_net_hint')
            if (-not (Ask-YesNo (T 'ask_token_again') $true)) { return $false }
            continue
        }
        if (-not $r.Data.ok) {
            Write-Warn2 ((T 'tg_rejected') -f [string]$r.Data.description)
            if (-not (Ask-YesNo (T 'ask_token_again') $true)) { return $false }
            continue
        }
        $script:BotUser = [string]$r.Data.result.username
        Write-Ok ((T 'tg_verified') -f $script:BotUser)
        return $true
    }
}

function Get-ChatIdFromBot {
    $chat = ''
    while (-not $chat) {
        # skip every update that was already queued before the user is asked to press Start
        $offset = 0
        for ($k = 0; $k -lt 10; $k++) {
            $q0 = @{ timeout = 0; limit = 100 }
            if ($offset -gt 0) { $q0['offset'] = $offset }
            $r0 = Invoke-Tg 'getUpdates' -Query $q0 -TimeoutSec 20
            if (-not ($r0.Ok -and $r0.Data -and $r0.Data.ok)) { break }
            $old = @($r0.Data.result)
            if ($old.Count -eq 0) { break }
            $lastId = $old[$old.Count - 1].update_id
            if ($null -eq $lastId) { break }
            $offset = [int64]$lastId + 1
        }

        Write-Host ''
        Write-Info ((T 'tg_open') -f $script:BotUser)
        Write-Info (T 'tg_press_start')
        Write-Hint (T 'tg_waiting')

        $deadline = (Get-Date).AddMinutes(3)
        $spinner = @('|', '/', '-', '\')
        $i = 0
        while ((Get-Date) -lt $deadline -and -not $chat) {
            $q = @{ timeout = 15; limit = 10 }
            if ($offset -gt 0) { $q['offset'] = $offset }
            $r = Invoke-Tg 'getUpdates' -Query $q -TimeoutSec 25
            if ($r.Ok -and $r.Data -and $r.Data.ok) {
                foreach ($u in @($r.Data.result)) {
                    $uid = $null
                    if ($null -ne $u.update_id) {
                        $uid = [int64]$u.update_id
                        if ($uid -ge $offset) { $offset = $uid + 1 }
                    }
                    $c = $null
                    if ($u.message -and $u.message.chat) { $c = $u.message.chat }
                    elseif ($u.edited_message -and $u.edited_message.chat) { $c = $u.edited_message.chat }
                    elseif ($u.my_chat_member -and $u.my_chat_member.chat) { $c = $u.my_chat_member.chat }
                    if ($c -and $null -ne $c.id) {
                        $id = [string]$c.id
                        if ($id -match '^-?\d+$') { $chat = $id; break }
                    }
                }
            } elseif (-not $r.Ok) {
                Start-Sleep -Milliseconds 800     # network hiccup: do not busy-loop
            }
            if (-not $chat) {
                $ch = $spinner[$i % 4]; $i++
                Write-Host ("`r" + ((T 'tg_spinner') -f $ch)) -NoNewline -ForegroundColor DarkGray
            }
        }
        Write-Host ''
    }
    return $chat
}

function Step-Telegram {
    Write-Step (T 'step_tg')
    if (-not (Connect-BotToken)) { return $false }
    $script:ChatId = Get-ChatIdFromBot
    if (-not $script:ChatId) {
        Write-Warn2 (T 'tg_timeout')
        Write-Hint (T 'tg_timeout_hint')
        while ($true) {
            $manual = Ask-Line (T 'tg_manual_chat')
            if ($manual -match '^-?\d+$') { $script:ChatId = $manual; break }
            if ($manual.ToLowerInvariant() -eq 'q') { return $false }
            if ($manual -eq '') { $script:ChatId = Get-ChatIdFromBot; if ($script:ChatId) { break } }
        }
    }
    Write-Ok ((T 'tg_chat_id') -f $script:ChatId)
    $sent = Send-TgMessage $script:ChatId ((T 'tg_confirm_msg') -f $script:BotUser)
    if ($sent) { Write-Ok (T 'tg_confirm_sent') }
    else { Write-Warn2 (T 'tg_confirm_fail') }
    return $true
}

# ------------------------------------------------------- firmware and ports

function Find-Firmware {
    if ($FirmwarePath -and (Test-Path -LiteralPath $FirmwarePath)) {
        return (Resolve-Path -LiteralPath $FirmwarePath).Path
    }
    $cands = @(
        (Join-Path $PSScriptRoot 'ps5-remote-factory.bin'),
        (Join-Path $PSScriptRoot '..\dist\ps5-remote-factory.bin'),
        (Join-Path $PSScriptRoot '..\ps5-remote-factory.bin'),
        (Join-Path $PSScriptRoot '..\..\dist\ps5-remote-factory.bin'),
        (Join-Path $PSScriptRoot '..\..\ps5-remote-factory.bin'),
        (Join-Path (Get-Location).Path 'ps5-remote-factory.bin'),
        (Join-Path (Get-Location).Path 'dist\ps5-remote-factory.bin')
    )
    foreach ($c in $cands) {
        if (Test-Path -LiteralPath $c) {
            $f = Get-Item -LiteralPath $c
            if ($f.Length -gt 200000) { return $f.FullName }
        }
    }
    return ''
}

function Get-Firmware {
    $f = Find-Firmware
    if ($f) { Write-Ok ((T 'fw_using') -f $f); return $f }
    Write-Warn2 (T 'fw_not_found')
    while ($true) {
        $ans = Ask-Line (T 'fw_ask_path')
        if ($ans) {
            $ans = $ans.Trim('"').Trim("'")
            if (Test-Path -LiteralPath $ans) {
                $it = Get-Item -LiteralPath $ans
                if ($it.Length -gt 200000) { return $it.FullName }
                Write-Warn2 (T 'fw_too_small')
            } else {
                Write-Warn2 (T 'fw_no_file')
            }
            continue
        }
        $dst = Join-Path $env:TEMP 'ps5-remote-factory.bin'
        Write-Info (T 'fw_downloading')
        try {
            Invoke-WebRequest -Uri $script:ReleaseBin -OutFile $dst -UseBasicParsing -TimeoutSec 120
            if ((Get-Item -LiteralPath $dst).Length -gt 200000) { Write-Ok ((T 'fw_downloaded') -f $dst); return $dst }
            Write-Warn2 (T 'fw_invalid')
        } catch {
            Write-Warn2 ((T 'fw_download_failed') -f $_.Exception.Message)
        }
        if (-not (Ask-YesNo (T 'ask_retry') $true)) { return '' }
    }
}

function Get-SerialPorts {
    $result = @()
    $byName = @{}
    try {
        $ports = @([System.IO.Ports.SerialPort]::GetPortNames())
    } catch { $ports = @() }
    try {
        $pnp = Get-CimInstance Win32_PnPEntity -ErrorAction Stop | Where-Object { $_.Name -match '\(COM\d+\)' }
        foreach ($d in $pnp) {
            if ($d.Name -match '\((COM\d+)\)') {
                $n = $Matches[1]
                $byName[$n] = [string]$d.Name
                if ($ports -notcontains $n) { $ports += $n }
            }
        }
    } catch {}
    foreach ($p in @($ports | Sort-Object -Unique)) {
        $desc = $byName[$p]
        if (-not $desc) { $desc = $p }
        $preferred = ($desc -match 'CH340|CH341|CP210|Silicon Labs|USB-SERIAL|USB Serial|Espressif|ESP32|FTDI|FT232|PL2303|Prolific')
        $result += [pscustomobject]@{ Port = $p; Desc = $desc; Preferred = $preferred }
    }
    return $result
}

function Select-ComPort {
    if ($ComPort -and $ComPort -match '^COM\d+$') { return $ComPort.ToUpperInvariant() }
    while ($true) {
        $ports = @(Get-SerialPorts)
        if ($ports.Count -eq 0) {
            Write-Warn2 (T 'com_none')
            Write-Hint (T 'com_none_hint1')
            Write-Hint (T 'com_none_hint2')
            $again = Ask-Line (T 'com_scan_prompt')
            if ($again -eq '') { continue }
            if ($again -match '^COM\d+$') { return $again.ToUpperInvariant() }
            if ($again.ToLowerInvariant() -eq 'q') { return '' }
            Write-Warn2 (T 'com_bad_name')
            continue
        }
        if ($ports.Count -eq 1) {
            $p = $ports[0]
            Write-Ok ((T 'com_found') -f $p.Port, $p.Desc)
            if (Ask-YesNo (T 'com_use') $true) { return $p.Port }
            continue
        }
        Write-Info (T 'com_list')
        for ($i = 0; $i -lt $ports.Count; $i++) {
            $tag = if ($ports[$i].Preferred) { ' (ESP32/USB serial)' } else { '' }
            Write-Host ("    [" + ($i + 1) + "] " + $ports[$i].Port + $tag + " - " + $ports[$i].Desc)
        }
        $sel = Ask-Line (T 'com_pick')
        if ($sel -eq '') { return $ports[0].Port }
        if ($sel -match '^\d+$' -and [int]$sel -ge 1 -and [int]$sel -le $ports.Count) { return $ports[[int]$sel - 1].Port }
        if ($sel -match '^COM\d+$') { return $sel.ToUpperInvariant() }
        Write-Warn2 (T 'com_bad_choice')
    }
}

function Invoke-Flash {
    param([string]$Port, [string]$Bin)
    $major = 0
    $r = Capture-Py @('-c', 'import esptool; print(esptool.__version__)')
    if ($r.Code -eq 0) {
        $m = [regex]::Match($r.Out, '(\d+)\.(\d+)')
        if ($m.Success) { $major = [int]$m.Groups[1].Value }
    }
    if ($major -le 0) { Write-Err (T 'esptool_fail'); return $false }

    $cmd = 'write-flash'; $oMode = '--flash-mode'; $oFreq = '--flash-freq'; $oSize = '--flash-size'
    $before = 'default-reset'; $after = 'hard-reset'
    if ($major -lt 5) {
        # esptool 4.x names
        $cmd = 'write_flash'; $oMode = '--flash_mode'; $oFreq = '--flash_freq'; $oSize = '--flash_size'
        $before = 'default_reset'; $after = 'hard_reset'
    }
    $eargs = @('-m', 'esptool', '--chip', 'esp32', '--port', $Port, '--baud', '460800',
               '--before', $before, '--after', $after,
               $cmd, $oMode, 'dio', $oFreq, '40m', $oSize, '4MB', '--erase-all', '0x0', $Bin)
    for ($try = 1; $try -le 3; $try++) {
        Write-Info ((T 'flash_progress') -f $Port, $try)
        Write-Hint (T 'flash_hint')
        $code = Run-Py $eargs
        if ($code -eq 0) { return $true }
        Write-Warn2 ((T 'flash_exit_code') -f $code)
        if ($try -lt 3) {
            if (-not (Ask-YesNo (T 'flash_retry') $true)) { return $false }
        }
    }
    return $false
}

# ------------------------------------------------------ ESP32 setup access point

function Get-WifiStatus {
    $out = @{}
    try {
        $lines = & netsh wlan show interfaces 2>$null
        foreach ($l in $lines) {
            if ($l -match '^\s*SSID\s*:\s*(.+?)\s*$') { $out.Ssid = $Matches[1].Trim() }
        }
    } catch {}
    return $out
}

function Test-HasWlan {
    if (-not (Get-Command netsh.exe -ErrorAction SilentlyContinue)) { return $false }
    try {
        $wl = & netsh wlan show interfaces 2>$null
        if ($wl -match '^\s*Name\s*:') { return $true }
    } catch {}
    return $false
}

function Find-SetupAp {
    $found = ''
    try {
        $scan = & netsh wlan show networks mode=bssid 2>$null
        foreach ($l in $scan) {
            if ($l -match '^\s*SSID\s+\d+\s*:\s*(PS5-Remote-[0-9A-Fa-f]{4})\s*$') { $found = $Matches[1].Trim() }
        }
    } catch {}
    return $found
}

function Test-SetupApHttp {
    try {
        $r = Invoke-WebRequest -Uri ($script:SetupUrl + '/api/settings') -UseBasicParsing -TimeoutSec 3
        return ($r.StatusCode -eq 200)
    } catch {
        try {
            if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 401) { return $true }
        } catch {}
        return $false
    }
}

function Restore-Wifi {
    if (-not $script:ApConnected) { return }
    $script:ApConnected = $false
    try { Start-Sleep -Seconds 3 } catch {}
    if ($script:OldSsid) {
        try {
            Write-Info ((T 'wifi_restore') -f $script:OldSsid)
            & netsh wlan connect name="$($script:OldSsid)" 2>$null | Out-Null
            Start-Sleep -Seconds 3
        } catch {}
    } else {
        try { & netsh wlan disconnect 2>$null | Out-Null } catch {}
    }
    if ($script:ApSsid) {
        try { & netsh wlan delete profile name="$($script:ApSsid)" 2>$null | Out-Null } catch {}
    }
}

function Connect-SetupAp {
    if (Test-SetupApHttp) { $script:ApConnected = $true; return $true }

    $canAuto = Test-HasWlan
    if ($canAuto) {
        $st = Get-WifiStatus
        if ($st.Ssid -and ($st.Ssid -notmatch '^PS5-Remote-')) { $script:OldSsid = $st.Ssid }
    }
    $script:ApSsid = ''

    Write-Info (T 'ap_waiting')
    if ($canAuto) {
        for ($round = 1; $round -le 60; $round++) {
            $script:ApSsid = Find-SetupAp
            if ($script:ApSsid) { break }
            if ($round % 4 -eq 0) { Write-Host ("`r" + ((T 'ap_scanning') -f $round)) -NoNewline }
            Start-Sleep -Seconds 1
        }
        Write-Host ''
    }

    if ($canAuto -and $script:ApSsid) {
        Write-Ok ((T 'ap_found') -f $script:ApSsid)
        Write-Info (T 'ap_connecting_auto')
        $profileFile = Join-Path $env:TEMP ('ps5remote-' + $script:ApSsid + '.xml')
        $xml = @"
<?xml version="1.0"?>
<WLANProfile xmlns="http://www.microsoft.com/networking/WLAN/profile/v1">
  <name>$($script:ApSsid)</name>
  <SSIDConfig><SSID><name>$($script:ApSsid)</name></SSID></SSIDConfig>
  <connectionType>ESS</connectionType>
  <connectionMode>manual</connectionMode>
  <MSM><security><authEncryption><authentication>open</authentication><encryption>none</encryption><useOneX>false</useOneX></authEncryption></security></MSM>
</WLANProfile>
"@
        try {
            Set-Content -LiteralPath $profileFile -Value $xml -Encoding ASCII
            & netsh wlan add profile filename="$profileFile" user=current 2>$null | Out-Null
            & netsh wlan connect name="$($script:ApSsid)" ssid="$($script:ApSsid)" 2>$null | Out-Null
        } catch {}
        for ($i = 0; $i -lt 25; $i++) {
            Start-Sleep -Seconds 1
            if (Test-SetupApHttp) {
                $script:ApConnected = $true
                Write-Ok (T 'ap_connected')
                return $true
            }
            Write-Host ("`r" + ((T 'ap_connecting') -f ($i + 1))) -NoNewline
        }
        Write-Host ''
        Write-Warn2 (T 'ap_auto_failed')
    } elseif (-not $canAuto) {
        Write-Warn2 (T 'ap_no_wifi')
        Write-Hint (T 'ap_no_wifi_hint')
    } else {
        Write-Warn2 (T 'ap_not_found')
        Write-Hint (T 'ap_not_found_hint')
    }

    if (-not $canAuto) { return $false }

    # manual fallback: the user picks the ESP32 network in Windows Wi-Fi list
    $apName = $script:ApSsid
    if (-not $apName) { $apName = 'PS5-Remote-XXXX' }
    Write-Host ''
    Write-Info ((T 'ap_manual') -f $apName)
    for ($try = 1; $try -le 10; $try++) {
        Pause-Any ((T 'ap_manual_check') -f $apName, $try)
        if (Test-SetupApHttp) {
            $script:ApConnected = $true
            $script:ApSsid = $apName
            Write-Ok (T 'ap_connected')
            return $true
        }
        Write-Warn2 ((T 'ap_unreachable') -f $script:SetupUrl)
    }
    return $false
}

function Invoke-SetupPost {
    param([string]$Path, [string]$Body, [bool]$WithAuth = $false)
    $uri = $script:SetupUrl + $Path
    $headers = @{}
    if ($WithAuth -and $script:UiPass) {
        $pair = 'setup:' + $script:UiPass
        $headers['Authorization'] = 'Basic ' + [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($pair))
    }
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Stop'
    try {
        $r = Invoke-WebRequest -Uri $uri -Method Post -Body $Body -ContentType 'application/x-www-form-urlencoded' -Headers $headers -UseBasicParsing -TimeoutSec 15
        return @{ Ok = ($r.StatusCode -ge 200 -and $r.StatusCode -lt 300); Body = [string]$r.Content; Error = '' }
    } catch {
        $msg = $_.Exception.Message
        try {
            if ($_.Exception.Response) {
                $sr = New-Object System.IO.StreamReader($_.Exception.Response.GetResponseStream())
                $b = $sr.ReadToEnd(); $sr.Close()
                if ($b) { $msg = $b }
            }
        } catch {}
        return @{ Ok = $false; Body = ''; Error = $msg }
    } finally {
        $ErrorActionPreference = $old
    }
}

# ----------------------------------------------------------------- wizard steps

function Show-Banner {
    try { Clear-Host } catch {}
    Write-Host '==============================================================' -ForegroundColor Yellow
    Write-Host ('  ' + (T 'notice_title')) -ForegroundColor Yellow
    Write-Host ('  ' + (T 'notice_line')) -ForegroundColor Yellow
    Write-Host '==============================================================' -ForegroundColor Yellow
    Write-Host ''
    Write-Host '==============================================================' -ForegroundColor Cyan
    Write-Host (T 'banner_title') -ForegroundColor Cyan
    Write-Host '==============================================================' -ForegroundColor Cyan
    Write-Host ''
    Write-Info (T 'banner_prepare')
    Write-Hint (T 'banner_1')
    Write-Hint (T 'banner_2')
    Write-Hint (T 'banner_3')
    Write-Hint (T 'banner_4')
    Write-Host ''
    Pause-Any (T 'banner_start')
}

function Test-Prereqs {
    Write-Step (T 'step_prereq')
    $script:Py = Find-Python
    if (-not $script:Py) { $script:Py = Install-Python }
    if (-not $script:Py) {
        Write-Err (T 'no_python')
        return $false
    }
    Write-Ok ((T 'python_path') -f $script:Py)
    if (-not (Ensure-PyModule 'esptool' 'esptool' (T 'esptool_label'))) { return $false }
    $ver = Capture-Py @('-c', 'import esptool; print(esptool.__version__)')
    if ($ver.Code -eq 0) {
        $v = (@($ver.Out -split "`r?`n")[0]).Trim()
        Write-Ok ('esptool ' + $v)
    }
    return $true
}

function Step-ReadAddresses {
    Write-Step (T 'step_addr')
    Write-Info (T 'addr_plug')
    Write-Hint (T 'addr_plug_hint')
    $go = Ask-Line (T 'addr_ask')
    $macs = $null
    if ($go.ToLowerInvariant() -ne 'm') { $macs = Read-ControllerMacs }

    if ($macs -and $macs.Console) {
        $name = $macs.Name; if (-not $name) { $name = T 'addr_default_pad' }
        Write-Ok ((T 'addr_pad_found') -f $name, $macs.Controller)
        Write-Ok ((T 'addr_ps5_found') -f $macs.Console)
        if (Ask-YesNo (T 'addr_correct') $true) {
            $script:ControllerMac = $macs.Controller
            $script:ConsoleMac = $macs.Console
            return $true
        }
        $macs = $null
    } elseif ($macs -and -not $macs.Console) {
        Write-Warn2 (T 'addr_no_console')
        Write-Hint (T 'addr_no_console_hint')
        if (Ask-YesNo ((T 'addr_use_pad_ask') -f $macs.Controller) $true) {
            $script:ControllerMac = $macs.Controller
            $script:ConsoleMac = Ask-Mac (T 'addr_ask_ps5')
            return $true
        }
        $macs = $null
    }

    Write-Host ''
    Write-Info (T 'addr_manual')
    $script:ControllerMac = Ask-Mac (T 'addr_ask_pad')
    $script:ConsoleMac = Ask-Mac (T 'addr_ask_ps5')
    return $true
}

function Read-Secret([string]$prompt) {
    $secure = Read-Host ('  ' + $prompt) -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

function Step-Wifi {
    Write-Step (T 'step_wifi')
    Write-Info (T 'wifi_24_hint')
    while ($true) {
        $ssid = Ask-Line (T 'wifi_ssid')
        if ($ssid.Length -ge 1 -and $ssid.Length -le 32) { break }
        Write-Warn2 (T 'wifi_ssid_bad')
    }
    while ($true) {
        $pass = Read-Secret (T 'wifi_pass')
        if ($pass.Length -gt 63) { Write-Warn2 (T 'wifi_pass_long'); continue }
        if ($pass.Length -gt 0 -and $pass.Length -lt 8) {
            Write-Warn2 (T 'wifi_pass_short')
            if (-not (Ask-YesNo (T 'wifi_pass_use') $false)) { continue }
        }
        break
    }
    $script:WifiSsid = $ssid
    $script:WifiPass = $pass
    Write-Ok ((T 'wifi_saved') -f $ssid)
    return $true
}

function Step-Extras {
    Write-Step (T 'step_extras')
    $script:Ps5Ip = ''
    $script:JbPort = '0'
    $script:UiPass = ''
    while ($true) {
        $ip = Ask-Line (T 'extras_ip')
        if ($ip -eq '') { break }
        if (Test-Ipv4 $ip) { $script:Ps5Ip = $ip; break }
        Write-Warn2 (T 'extras_ip_bad')
    }
    while ($true) {
        $jp = Ask-Line (T 'extras_jb')
        if ($jp -eq '') { $script:JbPort = '0'; break }
        if ($jp -match '^\d+$' -and [int]$jp -ge 0 -and [int]$jp -le 65535) { $script:JbPort = [string][int]$jp; break }
        Write-Warn2 (T 'extras_jb_bad')
    }
    while ($true) {
        $up = Read-Secret (T 'extras_uipass')
        if ($up.Length -eq 0) { break }
        if ($up.Length -gt 32) { Write-Warn2 (T 'extras_uipass_long'); continue }
        if ($up -match '[^ -~]') { Write-Warn2 (T 'extras_uipass_ascii'); continue }
        $up2 = Read-Secret (T 'extras_uipass_again')
        if ($up -cne $up2) { Write-Warn2 (T 'extras_uipass_mismatch'); continue }
        $script:UiPass = $up
        break
    }
    return $true
}

function Step-Flash {
    Write-Step (T 'step_flash')
    $bin = Get-Firmware
    if (-not $bin) { Write-Err (T 'flash_no_fw'); return $false }
    Write-Info (T 'flash_note')
    Pause-Any (T 'flash_plug')
    $port = Select-ComPort
    if (-not $port) { Write-Err (T 'flash_no_port'); return $false }
    $script:EspPort = $port
    Write-Info (T 'flash_start')
    $ok = Invoke-Flash -Port $port -Bin $bin
    if (-not $ok) { Write-Err (T 'flash_failed'); return $false }
    Write-Ok (T 'flash_ok')
    return $true
}

function Step-Configure {
    Write-Step (T 'step_config')
    Write-Info (T 'config_restart')
    Pause-Any (T 'config_start')
    if (-not (Connect-SetupAp)) {
        Write-Err (T 'config_no_ap')
        Write-Hint (T 'config_no_ap_hint')
        return $false
    }

    $ready = $false
    for ($i = 0; $i -lt 20; $i++) {
        if (Test-SetupApHttp) { $ready = $true; break }
        Start-Sleep -Milliseconds 700
    }
    if (-not $ready) { Write-Err (T 'config_not_ready'); return $false }

    $pairs = @()
    $pairs += 'controller_mac=' + [uri]::EscapeDataString($script:ControllerMac)
    $pairs += 'console_mac=' + [uri]::EscapeDataString($script:ConsoleMac)
    $pairs += 'jb_port=' + [uri]::EscapeDataString($script:JbPort)
    $pairs += 'tg_token=' + [uri]::EscapeDataString($script:Token)
    $pairs += 'tg_chat_id=' + [uri]::EscapeDataString($script:ChatId)
    if ($script:Ps5Ip) { $pairs += 'ps5_ip=' + [uri]::EscapeDataString($script:Ps5Ip) }
    if ($script:UiPass) { $pairs += 'ui_pass=' + [uri]::EscapeDataString($script:UiPass) }

    Write-Info (T 'config_writing')
    $r = Invoke-SetupPost '/api/settings' ($pairs -join '&') $false
    if (-not $r.Ok) {
        Write-Err ((T 'config_write_fail') -f $r.Error)
        return $false
    }
    Write-Ok (T 'config_saved')

    $body = 'ssid=' + [uri]::EscapeDataString($script:WifiSsid) + '&password=' + [uri]::EscapeDataString($script:WifiPass)
    Write-Info ((T 'config_sending_wifi') -f $script:WifiSsid)
    $r = Invoke-SetupPost '/api/wifi' $body $true
    if (-not $r.Ok) {
        Write-Err ((T 'config_wifi_fail') -f $r.Error)
        return $false
    }
    Write-Ok (T 'config_wifi_ok')
    Start-Sleep -Seconds 2
    Restore-Wifi
    return $true
}

function Show-Summary {
    Write-Host ''
    Write-Host '==============================================================' -ForegroundColor Green
    Write-Host (T 'done_title') -ForegroundColor Green
    Write-Host '==============================================================' -ForegroundColor Green
    Write-Host ''
    Write-Info ((T 'sum_bot') -f $script:BotUser)
    Write-Info ((T 'sum_chat') -f $script:ChatId)
    Write-Info ((T 'sum_pad') -f $script:ControllerMac)
    Write-Info ((T 'sum_ps5') -f $script:ConsoleMac)
    if ($script:Ps5Ip) { Write-Info ((T 'sum_ip') -f $script:Ps5Ip) }
    Write-Host ''
    Write-Host ('  ' + (T 'sum_todo')) -ForegroundColor White
    Write-Hint (T 'sum_1')
    Write-Hint (T 'sum_2')
    Write-Hint (T 'sum_3')
    Write-Hint ((T 'sum_4') -f $script:BotUser)
    Write-Hint (T 'sum_5')
    Write-Host ''
    Write-Hint (T 'sum_web')
    if ($script:UiPass) { Write-Hint (T 'sum_web_pass') }
    Write-Host ''
    if (Ask-YesNo (T 'sum_test_ask') $false) {
        Write-Info (T 'sum_test_wait')
        Start-Sleep -Seconds 20
        if (Send-TgMessage $script:ChatId (T 'sum_test_msg')) {
            Write-Ok (T 'sum_test_ok')
        } else {
            Write-Warn2 (T 'sum_test_fail')
        }
    }
    Write-Host ''
    Pause-Any (T 'press_close')
}

# ------------------------------------------------------------------------ main

try {
    Select-Language
    Show-Banner
    if (-not (Test-Prereqs)) { throw (T 'main_no_tools') }
    if (-not (Step-ReadAddresses)) { throw (T 'main_no_mac') }
    [void](Step-Wifi)
    if (-not (Step-Telegram)) { throw (T 'main_no_tg') }
    [void](Step-Extras)
    if (-not (Step-Flash)) { throw (T 'main_flash_fail') }
    if (-not (Step-Configure)) { throw (T 'main_config_fail') }
    Show-Summary
} catch {
    Write-Host ''
    Write-Err ((T 'main_stopped') -f $_.Exception.Message)
    Write-Host ''
    Pause-Any (T 'press_close')
    exit 1
} finally {
    # never leave the PC on the ESP32 setup Wi-Fi
    if ($script:ApConnected) { try { Restore-Wifi } catch {} }
}
