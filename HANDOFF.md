# FeatherTS (Feather x TrollStore All-in-One) — Handoff Report

## 1. Tổng quan tiến độ (Phase 1 → Phase 4)

| Phase | Mục tiêu | Trạng thái | Chi tiết chính |
|---|---|---|---|
| **Phase 0** | Chuẩn bị fork, bộ script tối ưu token (`scripts/`), kiểm tra toolchain | **DONE** | Tạo fork `FeatherTS/` (giữ nguyên bản gốc `feather-1.4.1/` & `TrollStore-2.1.1/`), init git, viết 6 scripts (`index_symbols.py`, `pbxproj_tool.py`, `build_check.py`, `plist_tool.py`, `bulk_cleanup.py`, `static_verify.py`). |
| **Phase 1** | Build `fastPathSign` & `trollstorehelper` độc lập + nhúng `ldid` + entitlements | **DONE** | Kéo `iPhoneOS16.5.sdk` vào `$THEOS/sdks/`, checkout `ChOma` commit `964023d` (đúng submodule của TrollStore 2.1.1), patch `RootHelper/main.m` tìm `ldid` theo `[getExecutablePath() stringByDeletingLastPathComponent]` (lưu patch tại `patches/roothelper_ldid.patch`), build thành công `fastPathSign` & `trollstorehelper` (arm64, ký CoreTrust + 21 entitlements), tải `ldid` arm64, nhúng vào `iOS/Resources/TrollStore/`, cấu hình `iOS/entitlements.plist` & `TSRootBinaries = ["trollstorehelper", "ldid"]`. |
| **Phase 2** | Cầu nối `TrollStoreBridge` & nâng cấp pipeline mod `AppSigner.swift` | **DONE** | Viết `Shared/Magic/TrollStoreBridge.{h,m}` (`spawnRoot` persona uid/gid=0, map đủ error code 166–185 + debug log, `installIPA`, `uninstallApp`, `enableJIT`, `modifyRegistration`, `refreshAppRegistrations`, `listInstalledApps`, `ensureLdidInstalled`). Giữ nguyên `TweakHandler.swift` + Mach-O (`InjectDyLib`, `ChangeDylibPath`, `ListDylibs`, `UninstallDylibs`); bỏ `zsign()` & `openssl_tools`. Bổ sung cập nhật `Info.plist` đầy đủ (`CFBundleIdentifier` đệ quy đồng bộ `PlugIns/*.appex`/`Extensions`/`Watch`, `WKCompanionAppBundleIdentifier`, `NSExtension`, `CFBundleDisplayName`/`CFBundleName` + `.lproj/InfoPlist.strings`, `CFBundleShortVersionString`/`CFBundleVersion`, xóa `TSPreAppliedExploitType`). |
| **Phase 3** | Gỡ hoàn toàn `.p12`, Certificates, PPQCheck & Vapor Server | **DONE** | Xóa sạch `Shared/Server/`, `iOS/Views/Settings/Certificates/`, `iOS/Views/Settings/Server Options/`, `CoreDataManager+Certificates.swift`, `CertificateModel.swift`, `CertData.swift`. Gỡ SPM `Vapor`/`NIOSSL` và sync group `Server` khỏi `project.pbxproj`. Viết lại `TransferPreview.swift` nén `Payload -> .ipa` -> gọi thẳng `TrollStoreBridge.installIPA` kèm nút **Force Install**, **Open App**, **Copy Debug Log**. |
| **Phase 4** | Tính năng All-in-One (`.tipa`, Installed Apps, Direct Install từ Repo, Makefile) | **DONE** | Đăng ký UTI `com.opa334.trollstore.tipa` + `.ipa` + `NSAllowsArbitraryLoads` (`http://` & `https://`); thêm chọn Export `.tipa` / `.ipa`; thêm tab **Installed** (`InstalledAppsViewController.swift`: Open, Enable JIT, User ↔ System, Uninstall, Refresh); thêm **Direct Install (TrollStore)** & **Download to Library (Mod)** trong tab Sources (`SourceAppActions.swift`, `SourceAppDownload.swift`, `SourceAppViewController.swift`); cập nhật `Makefile` xuất & verify `packages/FeatherTS.tipa`. |

---

## 2. Kết quả Build & Verification đã chạy

- **`Exploits/fastPathSign`**: `PASS` (0 errors, 0 warnings) — macOS binary sẵn sàng tại `../TrollStore-2.1.1/Exploits/fastPathSign/fastPathSign`.
- **`RootHelper` (`trollstorehelper`)**: `PASS` (0 errors, 8.2s) — `Mach-O 64-bit executable arm64`, đã ký CoreTrust với 21 entitlements (`platform-application`, `no-sandbox`, `container-manager`, `mobileinstall.allowedSPI`, v.v.).
- **`ldid` arm64**: Đã đóng gói sẵn tại `iOS/Resources/TrollStore/ldid` (`Mach-O 64-bit executable arm64`), đồng thời có fallback tự tải khi khởi chạy (`ensureLdidInstalled`).
- **`scripts/static_verify.py`**: **ALL 7/7 CHECKS PASSED**
  - `swiftc -parse`: **89/89** file Swift hợp lệ (0 lỗi cú pháp).
  - `swiftc -typecheck` (với `TrollStoreBridge.h` + `iPhoneOS16.5.sdk`): **PASS** (0 lỗi kiểu/signature bridging Swift ↔ ObjC).
  - `clang -fobjc-arc -fsyntax-only` (`TrollStoreBridge.m`, `arm64-apple-ios15.0`): **PASS**.
  - `clang++ -ObjC++ -fsyntax-only` (`zsign/zsign.mm`, `arm64-apple-ios15.0`): **PASS**.
  - `plutil -lint`: `project.pbxproj`, `iOS/Info.plist`, `iOS/entitlements.plist` — **ALL OK**.
  - `orphan symbol scan`: **0** tham chiếu mồ côi tới `Vapor`, `NIOSSL`, `Installer`, `Certificates`, `ServerOptions`, `certAlert`, `resignApp`, `signAppWithZSign`.
  - `pbxproj & disk sync`: **100% đồng bộ**.
- **`xcodebuild` + `make package && make verify`**: **PASS** (`0 errors`, 44.4s) — Đã xuất và kiểm tra thành công **`packages/FeatherTS.tipa` (8.0 MB)**:
  - `Payload/feather.app/feather` (`Mach-O 64-bit arm64`, ký CoreTrust `fastPathSign`, 16 entitlements chuẩn TrollStore GUI app).
  - `Payload/feather.app/trollstorehelper` (`Mach-O 64-bit arm64`, ký CoreTrust `fastPathSign`, 21 entitlements RootHelper).
  - `Payload/feather.app/ldid` (`Mach-O 64-bit arm64`).
  - `Payload/feather.app/Info.plist`: `MinimumOSVersion = 15.0`, `TSRootBinaries = ["trollstorehelper", "ldid"]`, đăng ký `.tipa` + `.ipa`, ATS mở cho `http://` & `https://`.

---

## 3. Cài đặt & Rebuild khi cần

- **Cài đặt lên iPhone (iOS 15.0+ có TrollStore)**: AirDrop / gửi file `FeatherTS/packages/FeatherTS.tipa` sang máy và mở bằng TrollStore để cài đặt.
- **Rebuild bất kỳ lúc nào**:
```bash
cd "/Volumes/HDD1TB/Feather x Trollstore/FeatherTS" && make package && make verify
```
