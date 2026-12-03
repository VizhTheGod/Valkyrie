//
//  TransferPreview.swift
//  FeatherTS
//
//  Direct TrollStore installation & .ipa/.tipa export sheet (no local Vapor server or itms-services).
//

import SwiftUI
import UIKit
import ZIPFoundation

enum TransferInstallState: Equatable {
	case packaging
	case installing(force: Bool)
	case readyToShare
	case succeeded(warning: String?)
	case failed(code: Int, message: String, canForce: Bool)
}

struct TransferPreview: View {
	@Environment(\.presentationMode) var presentationMode

	let appPath: String
	let appName: String
	let bundleId: String
	let isSharing: Bool
	let directArchiveURL: URL?
	let exportExtension: String

	@State private var state: TransferInstallState = .packaging
	@State private var archivedURL: URL?
	@State private var tempDirectoryToClean: URL?
	@State private var debugLog: String = ""
	@State private var copiedLog: Bool = false
	@State private var showShareSheet: Bool = false

	init(
		appPath: String,
		appName: String,
		bundleId: String = "",
		isSharing: Bool = false,
		directArchiveURL: URL? = nil,
		exportExtension: String = Preferences.defaultExportFormat
	) {
		self.appPath = appPath
		self.appName = appName
		self.bundleId = bundleId
		self.isSharing = isSharing
		self.directArchiveURL = directArchiveURL
		self.exportExtension = exportExtension == "ipa" ? "ipa" : "tipa"
	}

	private var iconName: String {
		switch state {
		case .packaging:
			return "archivebox.fill"
		case .installing:
			return "arrow.down.app.fill"
		case .readyToShare:
			return "square.and.arrow.up.circle.fill"
		case .succeeded(let warning):
			return warning == nil ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"
		case .failed:
			return "xmark.octagon.fill"
		}
	}

	private var iconColor: Color {
		switch state {
		case .packaging, .installing:
			return Color.accentColor
		case .readyToShare, .succeeded(nil):
			return .green
		case .succeeded(.some):
			return .orange
		case .failed:
			return .red
		}
	}

	private var statusTitle: String {
		switch state {
		case .packaging:
			return isSharing ? "Packaging .\(exportExtension)..." : String.localized("TRANSFER_PREVIEW_PACKAGING")
		case .installing(let force):
			return force ? "Force installing via TrollStore..." : "Installing via TrollStore..."
		case .readyToShare:
			return String.localized("TRANSFER_PREVIEW_COMPLETED")
		case .succeeded(let warning):
			return warning == nil ? "Installed \(appName)" : "Installed with Warning"
		case .failed(let code, _, _):
			return "Install Failed (Code \(code))"
		}
	}

	private var statusDetail: String? {
		switch state {
		case .succeeded(let warning):
			return warning
		case .failed(_, let message, _):
			return message
		default:
			return nil
		}
	}

	var body: some View {
		VStack(spacing: 16) {
			Spacer()

			VStack(spacing: 14) {
				if case .packaging = state {
					ProgressView()
						.scaleEffect(1.2)
				} else if case .installing = state {
					ProgressView()
						.scaleEffect(1.2)
				} else {
					Image(systemName: iconName)
						.resizable()
						.scaledToFit()
						.frame(width: 44, height: 44)
						.foregroundColor(iconColor)
				}

				Text(statusTitle)
					.font(.system(.headline, design: .rounded))
					.multilineTextAlignment(.center)

				if let detail = statusDetail, !detail.isEmpty {
					Text(detail)
						.font(.system(.footnote, design: .rounded))
						.foregroundColor(.secondary)
						.multilineTextAlignment(.center)
						.padding(.horizontal, 12)
				}
			}

			actionButtons

			Spacer()
		}
		.padding()
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(Color(UIColor.quaternarySystemFill))
		.cornerRadius(14)
		.padding()
		.onAppear {
			startWorkflow()
		}
		.onDisappear {
			cleanupTempFiles()
		}
		.sheet(isPresented: $showShareSheet) {
			if let url = archivedURL {
				ActivityViewController(activityItems: [url])
			}
		}
		.animation(.easeInOut(duration: 0.2), value: state)
	}

	@ViewBuilder
	private var actionButtons: some View {
		switch state {
		case .succeeded:
			HStack(spacing: 12) {
				if !bundleId.isEmpty {
					Button {
						_ = TrollStoreBridge.shared().openApp(withBundleID: bundleId)
						presentationMode.wrappedValue.dismiss()
					} label: {
						Label("Open App", systemImage: "arrow.up.forward.app")
							.font(.subheadline.bold())
							.padding(.horizontal, 16)
							.padding(.vertical, 10)
							.background(Color.accentColor)
							.foregroundColor(.white)
							.cornerRadius(10)
					}
				}
				Button("Done") {
					presentationMode.wrappedValue.dismiss()
				}
				.font(.subheadline.bold())
				.padding(.horizontal, 16)
				.padding(.vertical, 10)
				.background(Color(UIColor.secondarySystemFill))
				.cornerRadius(10)
			}

		case .failed(_, _, let canForce):
			VStack(spacing: 10) {
				HStack(spacing: 10) {
					if canForce || !isSharing {
						Button {
							if let ipa = archivedURL {
								runTrollStoreInstall(ipaURL: ipa, force: true)
							} else {
								runDirectAppBundleInstall(force: true)
							}
						} label: {
							Label("Force Install", systemImage: "bolt.fill")
								.font(.subheadline.bold())
								.padding(.horizontal, 14)
								.padding(.vertical, 10)
								.background(Color.orange)
								.foregroundColor(.white)
								.cornerRadius(10)
						}
					}

					if !debugLog.isEmpty {
						Button {
							UIPasteboard.general.string = debugLog
							copiedLog = true
						} label: {
							Label(copiedLog ? "Copied Log" : "Copy Debug Log", systemImage: copiedLog ? "checkmark" : "doc.on.doc")
								.font(.subheadline.bold())
								.padding(.horizontal, 14)
								.padding(.vertical, 10)
								.background(Color(UIColor.secondarySystemFill))
								.cornerRadius(10)
						}
					}
				}

				Button("Close") {
					presentationMode.wrappedValue.dismiss()
				}
				.font(.footnote)
				.foregroundColor(.secondary)
			}

		case .readyToShare:
			HStack(spacing: 12) {
				Button {
					showShareSheet = true
				} label: {
					Label("Share .\(exportExtension)", systemImage: "square.and.arrow.up")
						.font(.subheadline.bold())
						.padding(.horizontal, 16)
						.padding(.vertical, 10)
						.background(Color.accentColor)
						.foregroundColor(.white)
						.cornerRadius(10)
				}
				Button("Done") {
					presentationMode.wrappedValue.dismiss()
				}
				.font(.subheadline)
				.padding(.horizontal, 14)
				.padding(.vertical, 10)
				.background(Color(UIColor.secondarySystemFill))
				.cornerRadius(10)
			}

		default:
			EmptyView()
		}
	}

	private func startWorkflow() {
		if let directURL = directArchiveURL {
			archivedURL = directURL
			if isSharing {
				state = .readyToShare
				showShareSheet = true
			} else {
				runTrollStoreInstall(ipaURL: directURL, force: false)
			}
			return
		}

		// Zero-zip direct install fast path: pass .app bundle directly to trollstorehelper install-app (APFS clonefile)
		if !isSharing {
			runDirectAppBundleInstall(force: false)
			return
		}

		archivePayload(at: appPath, with: appName, ext: exportExtension) { result in
			switch result {
			case .success(let (archiveURL, tempDir)):
				self.archivedURL = archiveURL
				self.tempDirectoryToClean = tempDir
				self.state = .readyToShare
				self.showShareSheet = true
			case .failure(let error):
				self.debugLog = "Archive packaging failed:\n\(error.localizedDescription)"
				self.state = .failed(code: 168, message: error.localizedDescription, canForce: false)
			}
		}
	}

	private func runDirectAppBundleInstall(force: Bool) {
		state = .installing(force: force)
		copiedLog = false

		let method: TSInstallMethod = (Preferences.trollStoreInstallMethod == 0) ? .installd : .custom
		let tStart = CFAbsoluteTimeGetCurrent()

		DispatchQueue.global(qos: .userInitiated).async {
			let result = TrollStoreBridge.shared().installAppBundle(atPath: appPath, force: force, method: method)
			let elapsed = CFAbsoluteTimeGetCurrent() - tStart
			DispatchQueue.main.async {
				self.debugLog = result.combinedLog
				Debug.shared.log(message: String(format: "[Perf] TrollStore install-app exit=%d in %.2fs: %@", result.exitCode, elapsed, result.errorMessage))

				if result.isSuccess {
					let warning = result.isNonFatalWarning ? result.errorMessage : nil
					self.state = .succeeded(warning: warning)
				} else {
					self.state = .failed(
						code: Int(result.exitCode),
						message: result.errorMessage,
						canForce: result.canForceInstall
					)
				}
			}
		}
	}

	private func runTrollStoreInstall(ipaURL: URL, force: Bool) {
		state = .installing(force: force)
		copiedLog = false

		let method: TSInstallMethod = (Preferences.trollStoreInstallMethod == 0) ? .installd : .custom
		let tStart = CFAbsoluteTimeGetCurrent()

		DispatchQueue.global(qos: .userInitiated).async {
			let result = TrollStoreBridge.shared().installIPA(atPath: ipaURL.path, force: force, method: method)
			let elapsed = CFAbsoluteTimeGetCurrent() - tStart
			DispatchQueue.main.async {
				self.debugLog = result.combinedLog
				Debug.shared.log(message: String(format: "[Perf] TrollStore install-ipa exit=%d in %.2fs: %@", result.exitCode, elapsed, result.errorMessage))

				if result.isSuccess {
					let warning = result.isNonFatalWarning ? result.errorMessage : nil
					self.state = .succeeded(warning: warning)
				} else {
					self.state = .failed(
						code: Int(result.exitCode),
						message: result.errorMessage,
						canForce: result.canForceInstall
					)
				}
			}
		}
	}

	private func archivePayload(
		at filePath: String,
		with fileName: String,
		ext: String,
		completion: @escaping (Result<(URL, URL), Error>) -> Void
	) {
		DispatchQueue.global(qos: .userInitiated).async {
			let tStart = CFAbsoluteTimeGetCurrent()
			let fm = FileManager.default
			let tempDirectory = fm.temporaryDirectory.appendingPathComponent("FeatherTS-\(UUID().uuidString)")
			let payloadPath = tempDirectory.appendingPathComponent("Payload")
			let sanitized = fileName
				.replacingOccurrences(of: "/", with: "_")
				.trimmingCharacters(in: .whitespacesAndNewlines)
			let safeName = sanitized.isEmpty ? "App" : sanitized
			let outArchive = tempDirectory.appendingPathComponent("\(safeName).\(ext)")

			do {
				try fm.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
				let srcURL = URL(fileURLWithPath: filePath)
				if srcURL.pathExtension.lowercased() == "app" {
					try fm.createDirectory(at: payloadPath, withIntermediateDirectories: true)
					try fm.copyItem(at: srcURL, to: payloadPath.appendingPathComponent(srcURL.lastPathComponent))
				} else {
					try fm.copyItem(atPath: filePath, toPath: payloadPath.path)
				}
				// Fast STORE (.none) packaging without Progress overhead (10-20x faster than Deflate)
				try fm.zipItem(at: payloadPath, to: outArchive, shouldKeepParent: true, compressionMethod: .none, progress: nil)
				try? fm.removeItem(at: payloadPath)
				Debug.shared.log(message: String(format: "[Perf] Export .%@ (STORE): %.2fs", ext, CFAbsoluteTimeGetCurrent() - tStart), type: .info)

				DispatchQueue.main.async {
					completion(.success((outArchive, tempDirectory)))
				}
			} catch {
				try? fm.removeItem(at: tempDirectory)
				Debug.shared.log(message: "Error creating archive: \(error)", type: .error)
				DispatchQueue.main.async {
					completion(.failure(error))
				}
			}
		}
	}

	private func cleanupTempFiles() {
		if let tempDir = tempDirectoryToClean {
			try? FileManager.default.removeItem(at: tempDir)
			tempDirectoryToClean = nil
		}
	}
}

struct ActivityViewController: UIViewControllerRepresentable {
	var activityItems: [Any]
	var applicationActivities: [UIActivity]? = nil

	func makeUIViewController(context: UIViewControllerRepresentableContext<ActivityViewController>) -> UIActivityViewController {
		return UIActivityViewController(activityItems: activityItems, applicationActivities: applicationActivities)
	}

	func updateUIViewController(_ uiViewController: UIActivityViewController, context: UIViewControllerRepresentableContext<ActivityViewController>) {}
}
