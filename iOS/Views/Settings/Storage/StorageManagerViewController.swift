//
//  StorageManagerViewController.swift
//  Valkyrie
//
//  Displays real-time disk usage for Unsigned Apps, Signed Apps, Temporary Files,
//  and Nuke Image Cache, with one-tap cache cleaning and safe confirmed cleanup.
//

import UIKit
import Nuke

final class StorageManagerViewController: UITableViewController {
	private struct StorageMetrics {
		var unsignedBytes: Int64 = 0
		var signedBytes: Int64 = 0
		var tempBytes: Int64 = 0
		var imageCacheBytes: Int64 = 0
		var isLoading: Bool = true

		var totalBytes: Int64 {
			unsignedBytes + signedBytes + tempBytes + imageCacheBytes
		}
	}

	private var metrics = StorageMetrics()

	init() {
		super.init(style: .insetGrouped)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override func viewDidLoad() {
		super.viewDidLoad()
		title = "Storage & Cache"
		navigationItem.largeTitleDisplayMode = .never

		let refresh = UIRefreshControl()
		refresh.addTarget(self, action: #selector(recalculateStorage), for: .valueChanged)
		refreshControl = refresh

		recalculateStorage()
	}

	@objc private func recalculateStorage() {
		metrics.isLoading = true
		tableView.reloadData()

		DispatchQueue.global(qos: .userInitiated).async {
			let docs = getDocumentsDirectory()
			let unsignedURL = docs.appendingPathComponent("Apps/Unsigned")
			let signedURL = docs.appendingPathComponent("Apps/Signed")
			let tempURL = FileManager.default.temporaryDirectory

			let unsignedSize = Self.directorySize(at: unsignedURL)
			let signedSize = Self.directorySize(at: signedURL)
			let tempSize = Self.directorySize(at: tempURL)

			var cacheSize = Int64(URLCache.shared.currentDiskUsage)
			if let nukeCache = ImagePipeline.shared.configuration.dataCache as? DataCache {
				cacheSize += Int64(nukeCache.totalSize)
			}

			let updated = StorageMetrics(
				unsignedBytes: unsignedSize,
				signedBytes: signedSize,
				tempBytes: tempSize,
				imageCacheBytes: cacheSize,
				isLoading: false
			)

			DispatchQueue.main.async {
				self.metrics = updated
				self.refreshControl?.endRefreshing()
				self.tableView.reloadData()
			}
		}
	}

	private static func directorySize(at url: URL) -> Int64 {
		let fm = FileManager.default
		guard fm.fileExists(atPath: url.path) else { return 0 }
		guard let enumerator = fm.enumerator(
			at: url,
			includingPropertiesForKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey],
			options: [],
			errorHandler: nil
		) else { return 0 }

		var total: Int64 = 0
		for case let fileURL as URL in enumerator {
			guard let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]),
				  vals.isRegularFile == true else { continue }
			total += Int64(vals.totalFileAllocatedSize ?? vals.fileSize ?? 0)
		}
		return total
	}

	private func formatBytes(_ bytes: Int64) -> String {
		if metrics.isLoading { return "Calculating..." }
		return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
	}

	// MARK: - TableView

	override func numberOfSections(in tableView: UITableView) -> Int {
		return 3
	}

	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch section {
		case 0: return 5
		case 1: return 1
		case 2: return 2
		default: return 0
		}
	}

	override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
		switch section {
		case 0: return "Disk Usage"
		case 1: return "Quick Clean"
		case 2: return "App Library Cleanup"
		default: return nil
		}
	}

	override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
		switch section {
		case 1: return "Clears temporary staging files and cached images without removing any apps in your Library."
		case 2: return "Deleting Unsigned or Signed app folders removes those entries from your Library (installed apps on your device are not affected)."
		default: return nil
		}
	}

	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = UITableViewCell(style: .value1, reuseIdentifier: "StorageCell")
		cell.accessoryType = .none

		switch (indexPath.section, indexPath.row) {
		case (0, 0):
			cell.textLabel?.text = "Downloaded Apps (Unsigned)"
			cell.detailTextLabel?.text = formatBytes(metrics.unsignedBytes)
			cell.imageView?.image = UIImage(systemName: "arrow.down.app")
			cell.selectionStyle = .none
		case (0, 1):
			cell.textLabel?.text = "Prepared Apps (Signed)"
			cell.detailTextLabel?.text = formatBytes(metrics.signedBytes)
			cell.imageView?.image = UIImage(systemName: "checkmark.seal")
			cell.selectionStyle = .none
		case (0, 2):
			cell.textLabel?.text = "Temporary Files"
			cell.detailTextLabel?.text = formatBytes(metrics.tempBytes)
			cell.imageView?.image = UIImage(systemName: "clock.arrow.circlepath")
			cell.selectionStyle = .none
		case (0, 3):
			cell.textLabel?.text = "Image Cache (Nuke)"
			cell.detailTextLabel?.text = formatBytes(metrics.imageCacheBytes)
			cell.imageView?.image = UIImage(systemName: "photo.stack")
			cell.selectionStyle = .none
		case (0, 4):
			cell.textLabel?.text = "Total Used"
			cell.textLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
			cell.detailTextLabel?.text = formatBytes(metrics.totalBytes)
			cell.detailTextLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
			cell.imageView?.image = UIImage(systemName: "internaldrive.fill")
			cell.selectionStyle = .none

		case (1, 0):
			cell.textLabel?.text = "Clear Temp & Image Cache"
			cell.textLabel?.textColor = .tintColor
			cell.imageView?.image = UIImage(systemName: "sparkles")
			cell.selectionStyle = .default

		case (2, 0):
			cell.textLabel?.text = "Clear Downloaded Apps (Unsigned)"
			cell.textLabel?.textColor = .systemRed
			cell.imageView?.image = UIImage(systemName: "trash")
			cell.imageView?.tintColor = .systemRed
			cell.selectionStyle = .default

		case (2, 1):
			cell.textLabel?.text = "Clear Prepared Apps (Signed)"
			cell.textLabel?.textColor = .systemRed
			cell.imageView?.image = UIImage(systemName: "trash.fill")
			cell.imageView?.tintColor = .systemRed
			cell.selectionStyle = .default

		default:
			break
		}

		return cell
	}

	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: true)

		switch (indexPath.section, indexPath.row) {
		case (1, 0):
			clearTempAndImageCache()
		case (2, 0):
			confirmAction(
				title: "Clear Downloaded Apps?",
				message: "This removes all imported/downloaded apps in Apps/Unsigned (\(formatBytes(metrics.unsignedBytes))). Installed apps will remain untouched."
			) {
				ResetDataClass.shared.deleteDownloadedApps()
				NotificationCenter.default.post(name: Notification.Name("lfetch"), object: nil)
				self.recalculateStorage()
			}
		case (2, 1):
			confirmAction(
				title: "Clear Prepared Apps?",
				message: "This removes all modded/prepared apps in Apps/Signed (\(formatBytes(metrics.signedBytes))). Installed apps will remain untouched."
			) {
				ResetDataClass.shared.deleteSignedApps()
				NotificationCenter.default.post(name: Notification.Name("lfetch"), object: nil)
				self.recalculateStorage()
			}
		default:
			break
		}
	}

	private func clearTempAndImageCache() {
		DispatchQueue.global(qos: .userInitiated).async {
			let fm = FileManager.default
			let tmpDir = fm.temporaryDirectory
			if let items = try? fm.contentsOfDirectory(at: tmpDir, includingPropertiesForKeys: nil) {
				for item in items {
					try? fm.removeItem(at: item)
				}
			}
			ResetDataClass.shared.clearNetworkCache()

			DispatchQueue.main.async {
				self.recalculateStorage()
				let alert = UIAlertController(
					title: "Cache Cleared",
					message: "Temporary files and Nuke image cache have been cleaned.",
					preferredStyle: .alert
				)
				alert.addAction(UIAlertAction(title: String.localized("OK"), style: .default))
				self.present(alert, animated: true)
			}
		}
	}

	private func confirmAction(title: String, message: String, onConfirm: @escaping () -> Void) {
		let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
		alert.addAction(UIAlertAction(title: String.localized("CANCEL"), style: .cancel))
		alert.addAction(UIAlertAction(title: String.localized("DELETE"), style: .destructive) { _ in
			onConfirm()
		})
		present(alert, animated: true)
	}
}
