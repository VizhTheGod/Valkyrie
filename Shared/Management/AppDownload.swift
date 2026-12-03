//
//  AppDownload.swift
//  feather
//
//  Created by samara on 6/29/24.
//  Copyright (c) 2024 Samara M (khcrysalis)
//

import Foundation
import ZIPFoundation
import UIKit
import CoreData

class AppDownload: NSObject {
	let progress = Progress(totalUnitCount: 100)
	var dldelegate: DownloadDelegate?
	var downloads = [URLSessionDownloadTask: (uuid: String, appuuid: String, destinationUrl: URL, completion: (String?, String?, Error?) -> Void)]()
	var DirectoryUUID: String?
	var AppUUID: String?
	private var downloadTask: URLSessionDownloadTask?
	private var session: URLSession?

	func downloadFile(url: URL, appuuid: String, completion: @escaping (String?, String?, Error?) -> Void) {
		let uuid = UUID().uuidString
		self.DirectoryUUID = uuid
		self.AppUUID = appuuid
		guard let folderUrl = createUuidDirectory(uuid: uuid) else {
			completion(nil, nil, NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "Failed to create directory"]))
			return
		}

		let rawName = url.lastPathComponent
		let fileName: String
		if rawName.isEmpty || rawName == "/" {
			fileName = "\(uuid).ipa"
		} else {
			fileName = rawName
		}
		let destinationUrl = folderUrl.appendingPathComponent(fileName)
		let sessionConfig = URLSessionConfiguration.default
		session = URLSession(configuration: sessionConfig, delegate: self, delegateQueue: nil)
		downloadTask = session?.downloadTask(with: url)

		downloads[downloadTask!] = (uuid: uuid, appuuid: appuuid, destinationUrl: destinationUrl, completion: completion)
		downloadTask!.resume()
	}
	
	func importFile(url: URL, uuid: String, completion: @escaping (URL?, Error?) -> Void) {
		guard let folderUrl = createUuidDirectory(uuid: uuid) else {
			completion(nil, NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "Failed to create directory"]))
			return
		}
		
		let fileName = url.lastPathComponent
		let destinationUrl = folderUrl.appendingPathComponent(fileName)
		
		do {
			let fileManager = FileManager.default
			try fileManager.moveItem(at: url, to: destinationUrl)
			completion(destinationUrl, nil)
		} catch {
			completion(nil, error)
		}
	}


	func cancelDownload() {
		Debug.shared.log(message: "AppDownload.cancelDownload: User cancelled the download", type: .info)
		downloadTask?.cancel()
		session?.invalidateAndCancel()
		downloadTask = nil
		session = nil
		progress.cancel()
	}

	func createUuidDirectory(uuid: String) -> URL? {
		let baseFolder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
		let folderUrl = baseFolder.appendingPathComponent("Apps/Unsigned").appendingPathComponent(uuid)

		do {
			try FileManager.default.createDirectory(at: folderUrl, withIntermediateDirectories: true, attributes: nil)
			return folderUrl
		} catch {
			return nil
		}
	}
	
	func extractCompressedBundle(
		packageURL: String,
		destinationDirectory: URL? = nil,
		removeArchiveAfterExtract: Bool = true,
		completion: @escaping (String?, Error?) -> Void
	) {
		let tStart = CFAbsoluteTimeGetCurrent()
		let fileURL = URL(fileURLWithPath: packageURL)
		let destinationURL = destinationDirectory ?? fileURL.deletingLastPathComponent()
		let fileManager = FileManager.default

		if !fileManager.fileExists(atPath: fileURL.path) {
			completion(nil, NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "File does not exist"]))
			return
		}

		do {
			if !fileManager.fileExists(atPath: destinationURL.path) {
				try fileManager.createDirectory(at: destinationURL, withIntermediateDirectories: true)
			}

			var usedNativeExtract = false
			let bridge = TrollStoreBridge.shared()
			if bridge.isRootHelperAvailable() {
				let res = bridge.extractArchive(atPath: fileURL.path, toDirectory: destinationURL.path)
				if res.exitCode == 0 {
					usedNativeExtract = true
				} else {
					Debug.shared.log(message: "[Perf] Native libarchive extract failed (code \(res.exitCode)), falling back to ZIPFoundation", type: .warning)
					let stalePayload = destinationURL.appendingPathComponent("Payload")
					if fileManager.fileExists(atPath: stalePayload.path) {
						try? fileManager.removeItem(at: stalePayload)
					}
				}
			}

			if !usedNativeExtract {
				// Fast pure-Swift fallback: skip CRC32 & avoid child Progress overhead
				try fileManager.unzipItem(at: fileURL, to: destinationURL, skipCRC32: true, progress: nil)
			}

			let extractElapsed = CFAbsoluteTimeGetCurrent() - tStart
			Debug.shared.log(message: String(format: "[Perf] extract (%@): %.2fs", usedNativeExtract ? "libarchive" : "ZIPFoundation-fast", extractElapsed), type: .info)

			if progress.isCancelled {
				if fileManager.fileExists(atPath: destinationURL.path) {
					try? fileManager.removeItem(at: destinationURL)
				}
				cancelDownload()
				completion(nil, NSError(domain: "", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unzip operation was cancelled"]))
				return
			}

			if removeArchiveAfterExtract {
				try? fileManager.removeItem(at: fileURL)
			}

			let payloadURL = destinationURL.appendingPathComponent("Payload")
			let contents = try fileManager.contentsOfDirectory(at: payloadURL, includingPropertiesForKeys: nil, options: [])

			if let appDirectory = contents.first(where: { $0.pathExtension.lowercased() == "app" }) {
				let targetURL = destinationURL.appendingPathComponent(appDirectory.lastPathComponent)
				if fileManager.fileExists(atPath: targetURL.path) {
					try fileManager.removeItem(at: targetURL)
				}
				try fileManager.moveItem(at: appDirectory, to: targetURL)
				try? fileManager.removeItem(at: payloadURL)

				let codeSignatureDirectory = targetURL.appendingPathComponent("_CodeSignature")
				if fileManager.fileExists(atPath: codeSignatureDirectory.path) {
					try? fileManager.removeItem(at: codeSignatureDirectory)
				}

				completion(targetURL.path, nil)
			} else {
				try? fileManager.removeItem(at: destinationURL)
				completion(nil, NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "No .app directory found in Payload"]))
			}
		} catch {
			Debug.shared.log(message: "\(error)", type: .error)
			if fileManager.fileExists(atPath: destinationURL.path) {
				try? fileManager.removeItem(at: destinationURL)
			}
			cancelDownload()
			completion(nil, error)
		}
	}



	func addToApps(bundlePath: String, uuid: String, sourceLocation: String? = nil, completion: @escaping (Error?) -> Void) {
		guard let bundle = Bundle(path: bundlePath) else {
			let error = NSError(domain: "Feather", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to load bundle at \(bundlePath)"])
			completion(error)
			return
		}

		if let infoDict = bundle.infoDictionary {

			var iconURL = ""
			if let iconsDict = infoDict["CFBundleIcons"] as? [String: Any],
			   let primaryIconsDict = iconsDict["CFBundlePrimaryIcon"] as? [String: Any],
			   let iconFiles = primaryIconsDict["CFBundleIconFiles"] as? [String],
			   let iconFileName = iconFiles.first,
			   let iconPath = bundle.path(forResource: iconFileName + "@2x", ofType: "png") {
				iconURL = "\(URL(string: iconPath)?.lastPathComponent ?? "")"
			}

			let appVersion = (infoDict["CFBundleShortVersionString"] as? String)
				?? (infoDict["CFBundleVersion"] as? String)
				?? "1.0"
			let appName = (infoDict["CFBundleDisplayName"] as? String)
				?? (infoDict["CFBundleName"] as? String)
				?? URL(fileURLWithPath: bundlePath).deletingPathExtension().lastPathComponent
			let appBundleId = (infoDict["CFBundleIdentifier"] as? String) ?? "unknown.bundle.id"
			let appFolderName = URL(fileURLWithPath: bundlePath).lastPathComponent

			CoreDataManager.shared.addToDownloadedApps(
				version: appVersion,
				name: appName,
				bundleidentifier: appBundleId,
				iconURL: iconURL,
				uuid: uuid,
				appPath: appFolderName,
				sourceLocation: sourceLocation) {_ in
			}

			completion(nil)
		} else {
			let error = NSError(domain: "Feather", code: 3, userInfo: [NSLocalizedDescriptionKey: "Info.plist not found in bundle at \(bundlePath)"])
			completion(error)
		}
	}
}

extension AppDownload: URLSessionDownloadDelegate {
	func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
		guard let download = downloads[downloadTask] else {
			return
		}
		let fileManager = FileManager.default
		do {
			try fileManager.moveItem(at: location, to: download.destinationUrl)
			download.completion(download.uuid, download.destinationUrl.path, nil)
		} catch {
			download.completion(download.uuid, download.destinationUrl.path, error)
		}
		downloads.removeValue(forKey: downloadTask)
	}

	func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
		guard let download = downloads[task as! URLSessionDownloadTask] else {
			return
		}
		if let error = error {
			download.completion(download.uuid, download.destinationUrl.path, error)
		}
		downloads.removeValue(forKey: task as! URLSessionDownloadTask)
	}

	func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
		let progress = CGFloat(totalBytesWritten) / CGFloat(totalBytesExpectedToWrite)
		if let uuid = downloads[downloadTask]?.appuuid {
			dldelegate?.updateDownloadProgress(progress: progress, uuid: uuid)
		}
	}
}
enum HandleIPAFileError: Error {
	case importFailed(String)
	case extractionFailed(String)
	case additionFailed(String)
}

func handleIPAFile(
	destinationURL: URL,
	uuid: String,
	dl: AppDownload,
	isOriginalExternalFile: Bool = false
) throws {
	let tTotalStart = CFAbsoluteTimeGetCurrent()
	let semaphore = DispatchSemaphore(value: 0)
	var functionError: Error? = nil

	DispatchQueue(label: "DL", qos: .userInitiated).async {
		guard let destFolder = dl.createUuidDirectory(uuid: uuid) else {
			functionError = HandleIPAFileError.importFailed("Failed to create destination directory.")
			semaphore.signal()
			return
		}

		let fm = FileManager.default
		var archiveToExtract = destinationURL
		var tempCopyURL: URL? = nil
		var removeAfter = !isOriginalExternalFile

		// Zero-copy fast path: extract directly from source URL if readable or rootHelper is available
		if isOriginalExternalFile && !fm.isReadableFile(atPath: destinationURL.path) && !TrollStoreBridge.shared().isRootHelperAvailable() {
			let tCopyStart = CFAbsoluteTimeGetCurrent()
			let staged = fm.temporaryDirectory.appendingPathComponent("import-\(uuid)-\(destinationURL.lastPathComponent)")
			do {
				try? fm.removeItem(at: staged)
				try fm.copyItem(at: destinationURL, to: staged)
				archiveToExtract = staged
				tempCopyURL = staged
				removeAfter = true
				Debug.shared.log(message: String(format: "[Perf] stage copy: %.2fs", CFAbsoluteTimeGetCurrent() - tCopyStart), type: .info)
			} catch {
				functionError = HandleIPAFileError.importFailed(error.localizedDescription)
				try? fm.removeItem(at: destFolder)
				semaphore.signal()
				return
			}
		} else {
			Debug.shared.log(message: "[Perf] stage copy: 0.00s (direct zero-copy)", type: .info)
		}

		let finishWithBundle: (String) -> Void = { validTargetBundle in
			let tAddStart = CFAbsoluteTimeGetCurrent()
			dl.addToApps(bundlePath: validTargetBundle, uuid: uuid, sourceLocation: "Imported") { error in
				if let error = error {
					functionError = HandleIPAFileError.additionFailed(error.localizedDescription)
				}
				let addElapsed = CFAbsoluteTimeGetCurrent() - tAddStart
				let totalElapsed = CFAbsoluteTimeGetCurrent() - tTotalStart
				Debug.shared.log(message: String(format: "[Perf] addToApps: %.2fs | Import total: %.2fs", addElapsed, totalElapsed), type: .info)
				if let tmp = tempCopyURL { try? fm.removeItem(at: tmp) }
				semaphore.signal()
			}
		}

		dl.extractCompressedBundle(
			packageURL: archiveToExtract.path,
			destinationDirectory: destFolder,
			removeArchiveAfterExtract: removeAfter
		) { bundle, error in
			if let validTargetBundle = bundle, error == nil {
				finishWithBundle(validTargetBundle)
				return
			}

			// Fallback if external file-provider URL could not be read directly: copy once to temp and retry
			if isOriginalExternalFile && tempCopyURL == nil {
				let tCopyStart = CFAbsoluteTimeGetCurrent()
				let staged = fm.temporaryDirectory.appendingPathComponent("import-\(uuid)-\(destinationURL.lastPathComponent)")
				do {
					try? fm.removeItem(at: staged)
					try fm.copyItem(at: destinationURL, to: staged)
					tempCopyURL = staged
					Debug.shared.log(message: String(format: "[Perf] fallback copy: %.2fs", CFAbsoluteTimeGetCurrent() - tCopyStart), type: .info)
					dl.extractCompressedBundle(
						packageURL: staged.path,
						destinationDirectory: destFolder,
						removeArchiveAfterExtract: true
					) { retryBundle, retryError in
						if let validBundle = retryBundle, retryError == nil {
							finishWithBundle(validBundle)
						} else {
							functionError = HandleIPAFileError.extractionFailed((retryError ?? error)?.localizedDescription ?? "Extraction failed.")
							try? fm.removeItem(at: staged)
							semaphore.signal()
						}
					}
					return
				} catch {
					functionError = HandleIPAFileError.importFailed(error.localizedDescription)
					try? fm.removeItem(at: staged)
					semaphore.signal()
					return
				}
			}

			functionError = HandleIPAFileError.extractionFailed(error?.localizedDescription ?? "Extraction failed.")
			if let tmp = tempCopyURL { try? fm.removeItem(at: tmp) }
			semaphore.signal()
		}
	}

	semaphore.wait()

	if let error = functionError {
		DispatchQueue.main.async {
			Debug.shared.log(message: error.localizedDescription, type: .error)
		}
		throw error
	} else {
		DispatchQueue.main.async {
			Debug.shared.log(message: "Done!", type: .success)
			NotificationCenter.default.post(name: Notification.Name("lfetch"), object: nil)
		}
	}
}
