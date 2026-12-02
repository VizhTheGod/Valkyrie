//
//  SourceAppActions.swift
//  FeatherTS
//
//  Supports both downloading to Library (for modding/tweak injection) and
//  1-tap Direct Install via TrollStore from Sources.
//

import Foundation
import UIKit
import Nuke
import AlertKit

extension SourceAppViewController {
	@objc func getButtonTapped(_ sender: UIButton) {
		let indexPath = IndexPath(row: sender.tag, section: 0)
		let app = isFiltering ? filteredApps[indexPath.row] : apps[indexPath.row]
		guard let downloadURL = app.versions?.first?.downloadURL ?? app.downloadURL else {
			return
		}

		let appUUID = app.bundleIdentifier

		if let task = DownloadTaskManager.shared.task(for: appUUID) {
			if case .inProgress = task.state {
				DownloadTaskManager.shared.cancelDownload(for: appUUID)
			}
		} else {
			let direct = UserDefaults.standard.signingOptions.immediatelyInstallFromSource
			startDownloadIfNeeded(
				for: indexPath,
				in: tableView,
				downloadURL: downloadURL,
				appUUID: appUUID,
				appName: app.name,
				sourceLocation: self.name ?? String.localized("UNKNOWN"),
				installDirectly: direct
			)
		}
	}

	@objc func getButtonHold(_ gesture: UILongPressGestureRecognizer) {
		guard gesture.state == .began,
			  let button = gesture.view as? UIButton else { return }

		let indexPath = IndexPath(row: button.tag, section: 0)
		let app = isFiltering ? filteredApps[indexPath.row] : apps[indexPath.row]
		let latestURL = app.versions?.first?.downloadURL ?? app.downloadURL
		let sourceName = self.name ?? String.localized("UNKNOWN")

		let alertController = UIAlertController(
			title: app.name,
			message: "Choose installation mode or version",
			preferredStyle: .actionSheet
		)

		if let url = latestURL {
			alertController.addAction(UIAlertAction(title: "Direct Install (TrollStore)", style: .default) { [weak self] _ in
				guard let self = self else { return }
				self.startDownloadIfNeeded(
					for: indexPath,
					in: self.tableView,
					downloadURL: url,
					appUUID: app.bundleIdentifier,
					appName: app.name,
					sourceLocation: sourceName,
					installDirectly: true
				)
			})

			alertController.addAction(UIAlertAction(title: "Download to Library (Mod)", style: .default) { [weak self] _ in
				guard let self = self else { return }
				self.startDownloadIfNeeded(
					for: indexPath,
					in: self.tableView,
					downloadURL: url,
					appUUID: app.bundleIdentifier,
					appName: app.name,
					sourceLocation: sourceName,
					installDirectly: false
				)
			})
		}

		if let sortedVersions = app.versions, sortedVersions.count > 1 {
			for version in sortedVersions {
				let versionString = version.version
				let downloadURL = version.downloadURL
				let action = UIAlertAction(title: "v\(versionString) → Library", style: .default) { [weak self] _ in
					guard let self = self else { return }
					self.startDownloadIfNeeded(
						for: indexPath,
						in: self.tableView,
						downloadURL: downloadURL,
						appUUID: app.bundleIdentifier,
						appName: app.name,
						sourceLocation: sourceName,
						installDirectly: false
					)
				}
				alertController.addAction(action)
			}
		}

		alertController.addAction(UIAlertAction(title: String.localized("CANCEL"), style: .cancel, handler: nil))

		if let popover = alertController.popoverPresentationController {
			popover.sourceView = button
			popover.sourceRect = button.bounds
		}

		DispatchQueue.main.async {
			self.present(alertController, animated: true, completion: nil)
		}
	}
}
