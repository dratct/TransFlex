---
title: Phím tắt
description: Mọi phím tắt trong TransFlex, và cách đổi chúng.
---

## Mở Popup

<kbd>⌥</kbd> <kbd>T</kbd> mở Popup từ bất kỳ app nào; bấm lần nữa để đóng.

Đổi phím ở **Settings → General → Popup → Open shortcut**.

## Phím tắt của từng preset

Mỗi preset có thể có bốn phím tắt riêng. Chưa phím nào được đặt sẵn; bạn tự ghi phím ở **Settings → Presets**, mục **Shortcuts**:

| Phím tắt | Tác dụng |
|---|---|
| **Choose this preset** | Chọn preset này cho Popup, và mở Popup nếu đang ẩn. |
| **Translate selection** | Copy đoạn bạn đang chọn trong app phía trước và hiện bản dịch trong một cửa sổ nhỏ. |
| **Replace selection** | Dịch đoạn đang chọn rồi dán bản dịch đè lên. Popup không mở. |
| **Translate area** | Đóng băng màn hình để bạn kéo chọn một phần bất kỳ, rồi hiện bản dịch của vùng đó trong một cửa sổ nhỏ. |

Translate selection và Replace selection cần quyền Accessibility; TransFlex sẽ xin quyền ở lần dùng đầu. Xem [Xử lý sự cố](/vi/docs/troubleshooting/). Translate area thì cần quyền Screen Recording; xem [Quyền riêng tư](/vi/docs/privacy/).

### Translate area, từng bước

1. Bấm phím tắt. Mọi màn hình đứng yên và tối đi.
2. Kéo chọn phần cần dịch. <kbd>Esc</kbd> để huỷ.
3. Cửa sổ nhỏ hiện bản dịch. Với preset không đọc ảnh, trước đó nó ghi **Reading text…** trong lúc máy bạn đọc chữ trong vùng.

### Replace selection, từng bước

1. Chọn một đoạn văn trong bất kỳ app nào rồi bấm phím tắt.
2. Một ô nhỏ cạnh con trỏ ghi **Translating with** kèm tên preset. <kbd>Esc</kbd> để huỷ.
3. Đoạn đang chọn được thay bằng bản dịch, và ô nhỏ ghi **Replaced · ⌘Z to undo**.

Clipboard của bạn được trả lại như cũ ngay sau đó. Nếu không thay được, app không đổi gì, để bản dịch trên clipboard cho bạn tự dán, và hiện một thông báo có nút **Open Popup** và **Retry**.

Mỗi phím tắt chỉ thuộc về một việc: ghi một phím đã có chỗ dùng sẽ bị từ chối.

## Trong Popup

| Phím | Tác dụng |
|---|---|
| <kbd>⌘</kbd> <kbd>⏎</kbd> | Dịch. Khi đã có kết quả: dịch lại đúng đoạn đó. |
| <kbd>⌘</kbd> <kbd>C</kbd> | Khi đang có kết quả: copy kết quả rồi đóng Popup. |
| <kbd>⌘</kbd> <kbd>N</kbd> | Mới: xoá văn bản, ảnh và kết quả. |
| <kbd>⌘</kbd> <kbd>I</kbd> | Ở cửa sổ nhỏ của Translate selection hoặc Translate area: hiện cả văn bản gốc. |
| <kbd>⌘</kbd> <kbd>P</kbd> | Ghim hoặc bỏ ghim Popup. Popup đã ghim vẫn mở khi bạn chuyển app, và kéo được bằng phần đầu cửa sổ. |
| <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>V</kbd> | Dán ảnh từ clipboard và dịch luôn. |
| <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>O</kbd> | Chọn một file ảnh. |
| <kbd>⌘</kbd> <kbd>Y</kbd> | Mở History. |
| <kbd>⌘</kbd> <kbd>,</kbd> | Mở Settings. |
| <kbd>Esc</kbd> | Dừng bản dịch đang chạy. Ở thẻ báo lỗi: quay lại văn bản của bạn. Còn lại thì đóng Popup. |

## Tự copy kết quả

Bản dịch hoàn tất chỉ được copy khi bạn bấm <kbd>⌘</kbd> <kbd>C</kbd> hoặc **Copy & Close**. Muốn mọi bản dịch hoàn tất đều được copy sẵn, bật **Settings → General → Popup → Copy result automatically**. Mặc định là tắt.

## Giữ bản dịch gần nhất

**Settings → General → Popup → Keep last translation** quyết định Popup hiện gì khi bạn mở lại: văn bản và kết quả lần trước, hay một Popup trống.

Các lựa chọn là **Don't keep**, từ **1** tới **5 minutes**, và **Always**. Mặc định là 2 phút, tính từ lúc Popup được ẩn lần cuối.
