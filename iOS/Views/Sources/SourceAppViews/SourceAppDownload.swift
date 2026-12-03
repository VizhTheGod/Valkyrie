//
//  SourceAppDownload.swift
//  FeatherTS
//

import Foundation
import UIKit
import SwiftUI
import Nuke
import AlertKit

extension SourceAppViewController: DownloadDelegate {
	func stopDownload(uuid: String) {
		DispatchQueue.main.async {
			if let task = DownloadTaskManager.shared.task(for: uuid) {
				task.cell.stopDownload()
				downloadTaskManager.removeTask(uuid: uuid)
			}
		}
	}

	func startDownload(uuid: String, indexPath: IndexPath) {
		DispatchQueue.main.async {
			if let task = DownloadTaskManager.shared.task(for: uuid) {
				task.cell.startDownload()
				downloadTaskManager.updateTask(uuid: uuid, state: .inProgress(progress: 0.0))
			}
		}
	}

	func updateDownloadProgress(progress: Double, uuid: String) {
		downloadTaskManager.updateTask(uuid: uuid, state: .inProgress(progress: progress))
	}
}

extension SourceAppViewController {
	func startDownloadIfNeeded(
		for indexPath: IndexPath,
		in tableView: UITableView,
		downloadURL: URL?,
		appUUID: String?,
		appName: String = "App",
		sourceLocation: String,
		installDirectly: Bool = false
	) {
		guard let downloadURL = downloadURL,
			  let appUUID = appUUID,
			  let cell = tableView.cellForRow(at: indexPath) as? AppTableViewCell else {
			return
		}

		if cell.appDownload == nil {
			cell.appDownload = AppDownload()
			cell.appDownload?.dldelegate = self
		}
		DispatchQueue(label: "DL", qos: .userInitiated).async {
			downloadTaskManager.addTask(uuid: appUUID, cell: cell, dl: cell.appDownload!)

			cell.appDownload?.downloadFile(url: downloadURL, appuuid: appUUID) { [weak self] (uuid, filePath, error) in
				guard let self = self else { return }
				if let error = error {
					downloadTaskManager.updateTask(uuid: appUUID, state: .failed(error: error))
					Debug.shared.log(message: error.localizedDescription, type: .error)
				} else if let uuid = uuid, let filePath = filePath {
					if installDirectly {
						downloadTaskManager.updateTask(uuid: appUUID, state: .completed)
						let archiveURL = URL(fileURLWithPath: filePath)
						DispatchQueue.main.async {
							self.presentDirectTrollStoreInstall(
								archiveURL: archiveURL,
								appName: appName,
								bundleId: appUUID
							)
						}
						return
					}

					cell.appDownload?.extractCompressedBundle(packageURL: filePath) { (targetBundle, error) in
						if let error = error {
							downloadTaskManager.updateTask(uuid: appUUID, state: .failed(error: error))
							Debug.shared.log(message: error.localizedDescription, type: .error)
						} else if let targetBundle = targetBundle {
							cell.appDownload?.addToApps(bundlePath: targetBundle, uuid: uuid, sourceLocation: sourceLocation) { error in
								if let error = error {
									downloadTaskManager.updateTask(uuid: appUUID, state: .failed(error: error))
									Debug.shared.log(message: error.localizedDescription, type: .error)
								} else {
									downloadTaskManager.updateTask(uuid: appUUID, state: .completed)
									Debug.shared.log(message: String.localized("DONE"), type: .success)
								}
							}
						}
					}
				}
			}

			self.startDownload(uuid: appUUID, indexPath: indexPath)
		}
	}

	private func presentDirectTrollStoreInstall(archiveURL: URL, appName: String, bundleId: String) {
		let preview = TransferPreview(
			appPath: "",
			appName: appName,
			bundleId: bundleId,
			isSharing: false,
			directArchiveURL: archiveURL
		)
		.onDisappear {
			try? FileManager.default.removeItem(at: archiveURL.deletingLastPathComponent())
		}

		let hosting = UIHostingController(rootView: preview)
		hosting.modalPresentationStyle = .pageSheet
		if let sheet = hosting.presentationController as? UISheetPresentationController {
			let detent: UISheetPresentationController.Detent = ._detent(withIdentifier: "FeatherTSDirectInstall", constant: 260.0)
			sheet.detents = [detent, .medium()]
			sheet.prefersGrabberVisible = true
		}
		self.present(hosting, animated: true)
	}
}

protocol DownloadDelegate: AnyObject {
	func updateDownloadProgress(progress: Double, uuid: String)
	func stopDownload(uuid: String)
}

extension UIViewController {
	func topMostViewController() -> UIViewController {
		if let presented = presentedViewController {
			return presented.topMostViewController()
		}
		if let navigation = self as? UINavigationController {
			return navigation.visibleViewController?.topMostViewController() ?? navigation
		}
		if let tab = self as? UITabBarController {
			return tab.selectedViewController?.topMostViewController() ?? tab
		}
		return self
	}
}
