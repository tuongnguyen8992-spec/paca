# Paca trên Render (bản chạy thử)

Nhánh `deploy/render`, dựa trên Paca v0.23.0. Một container chạy Caddy, web, API,
realtime và Valkey. File: `Dockerfile.render`, `deploy/render/start.sh`, `render.yaml`.

- Database: dùng chung máy chủ `kaneo-db`, tách riêng database `paca`.
- Tài khoản đầu tiên: `admin`; mật khẩu nằm ở Render > paca > Environment > `ADMIN_PASSWORD`.
- Không có agent-runner: dịch vụ này cần Docker socket, Render không cấp.
  MCP vẫn dùng được từ máy cá nhân.
- Chưa có nơi lưu tệp: tải tệp lên sẽ lỗi. Bật bằng Cloudflare R2:
  `STORAGE_PROVIDER=s3`, `STORAGE_ENDPOINT=<account>.r2.cloudflarestorage.com`,
  `STORAGE_REGION=auto`, `STORAGE_USE_SSL=true`, `STORAGE_BUCKET`,
  `STORAGE_ACCESS_KEY_ID`, `STORAGE_SECRET_ACCESS_KEY`, và `PLUGINS_STORE=s3`
  để plugin không mất khi container khởi động lại.
- Khi chưa có R2, tệp plugin mất sau mỗi lần ngủ hoặc deploy lại.
- Đổi `ENCRYPTION_SEED` sẽ làm hỏng các khóa đã lưu trong Paca.
