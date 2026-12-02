//
//  SettingsViewController.swift
//  FeatherTS
//

import UIKit
import Nuke
import SwiftUI

class SettingsViewController: FRSTableViewController {
	let aboutSection = [
		String.localized("SETTINGS_VIEW_CONTROLLER_CELL_ABOUT", arguments: "FeatherTS"),
		String.localized("SETTINGS_VIEW_CONTROLLER_CELL_SUBMIT_FEEDBACK"),
		String.localized("SETTINGS_VIEW_CONTROLLER_CELL_GITHUB")
	]

	let displaySection = [
		String.localized("SETTINGS_VIEW_CONTROLLER_CELL_DISPLAY"),
		String.localized("SETTINGS_VIEW_CONTROLLER_CELL_APP_ICON")
	]

	let trollStoreSection = [
		"TrollStore Engine Status",
		"Install Method",
		"Refresh App Registrations",
		String.localized("SETTINGS_VIEW_CONTROLLER_CELL_SIGN_OPTIONS")
	]

	let logsSection = [
		String.localized("SETTINGS_VIEW_CONTROLLER_CELL_VIEW_LOGS")
	]

	let foldersSection = [
		String.localized("SETTINGS_VIEW_CONTROLLER_CELL_APPS_FOLDER")
	]

	let resetSection = [
		String.localized("SETTINGS_VIEW_CONTROLLER_CELL_RESET"),
		String.localized("SETTINGS_VIEW_CONTROLLER_CELL_RESET_ALL")
	]

	override func viewDidLoad() {
		super.viewDidLoad()

		tableData = [
			aboutSection,
			displaySection,
			trollStoreSection,
			logsSection,
			foldersSection,
			resetSection
		]

		sectionTitles = [
			"",
			"",
			"TrollStore",
			"",
			"",
			""
		]
		ensureTableDataHasSections()
		seeIfDonateShouldAppear()
		setupNavigation()
	}

	fileprivate func seeIfDonateShouldAppear() {
		if !Preferences.beta {
			let donateSection = ["Donate"]
			tableData.insert(donateSection, at: 0)
			sectionTitles.insert("", at: 0)
		}
	}

	override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)
		self.tableView.reloadData()
	}

	fileprivate func setupNavigation() {
		self.title = String.localized("TAB_SETTINGS")
	}
}

extension SettingsViewController {
	override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
		if Preferences.beta && section == 0 {
			return String.localized("SETTINGS_VIEW_CONTROLLER_SECTION_FOOTER_ISSUES")
		} else if !Preferences.beta && section == 1 {
			return String.localized("SETTINGS_VIEW_CONTROLLER_SECTION_FOOTER_ISSUES")
		}

		switch section {
		case sectionTitles.count - 1:
			return "FeatherTS \(AppDelegate().logAppVersionInfo()) • iOS \(UIDevice.current.systemVersion)"
		default:
			return nil
		}
	}

	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let reuseIdentifier = "Cell"
		var cell = UITableViewCell(style: .value1, reuseIdentifier: reuseIdentifier)
		cell.accessoryType = .none
		cell.selectionStyle = .none

		let cellText = tableData[indexPath.section][indexPath.row]
		cell.textLabel?.text = cellText

		switch cellText {
		case "Donate":
			cell = DonationTableViewCell(style: .default, reuseIdentifier: "D")
			cell.selectionStyle = .none

		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_ABOUT", arguments: "FeatherTS"):
			cell.setAccessoryIcon(with: "info.circle")
			cell.selectionStyle = .default
		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_SUBMIT_FEEDBACK"),
			 String.localized("SETTINGS_VIEW_CONTROLLER_CELL_GITHUB"):
			cell.textLabel?.textColor = .tintColor
			cell.setAccessoryIcon(with: "safari")
			cell.selectionStyle = .default

		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_DISPLAY"):
			cell.setAccessoryIcon(with: "paintbrush")
			cell.selectionStyle = .default
		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_APP_ICON"):
			cell.setAccessoryIcon(with: "app.dashed")
			cell.selectionStyle = .default

		case "TrollStore Engine Status":
			let bridge = TrollStoreBridge.shared()
			let helperOK = bridge.isRootHelperAvailable()
			let ldidOK = bridge.isLdidInstalled()
			cell.detailTextLabel?.text = (helperOK && ldidOK) ? "Ready" : (!helperOK ? "Missing Helper" : "Install ldid")
			cell.detailTextLabel?.textColor = (helperOK && ldidOK) ? .systemGreen : .systemOrange
			cell.setAccessoryIcon(with: (helperOK && ldidOK) ? "checkmark.shield.fill" : "exclamationmark.triangle.fill",
								  tintColor: (helperOK && ldidOK) ? .systemGreen : .systemOrange)
			cell.selectionStyle = .default

		case "Install Method":
			cell.detailTextLabel?.text = Preferences.trollStoreInstallMethod == 1 ? "Custom" : "installd"
			cell.setAccessoryIcon(with: "arrow.triangle.2.circlepath")
			cell.selectionStyle = .default

		case "Refresh App Registrations":
			cell.textLabel?.textColor = .tintColor
			cell.setAccessoryIcon(with: "arrow.clockwise")
			cell.selectionStyle = .default

		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_SIGN_OPTIONS"):
			cell.setAccessoryIcon(with: "slider.horizontal.3")
			cell.selectionStyle = .default

		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_VIEW_LOGS"):
			cell.setAccessoryIcon(with: "newspaper")
			cell.selectionStyle = .default

		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_APPS_FOLDER"):
			cell.accessoryType = .disclosureIndicator
			cell.textLabel?.textColor = .tintColor
			cell.selectionStyle = .default

		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_RESET"),
			 String.localized("SETTINGS_VIEW_CONTROLLER_CELL_RESET_ALL"):
			cell.textLabel?.textColor = .tintColor
			cell.accessoryType = .disclosureIndicator
			cell.selectionStyle = .default

		default:
			break
		}

		return cell
	}

	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		let itemTapped = tableData[indexPath.section][indexPath.row]
		switch itemTapped {
		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_ABOUT", arguments: "FeatherTS"):
			let l = AboutViewController()
			navigationController?.pushViewController(l, animated: true)
		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_GITHUB"):
			if let url = URL(string: "https://github.com/khcrysalis/Feather") {
				UIApplication.shared.open(url, options: [:], completionHandler: nil)
			}
		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_SUBMIT_FEEDBACK"):
			if let url = URL(string: "https://github.com/khcrysalis/Feather/issues") {
				UIApplication.shared.open(url, options: [:], completionHandler: nil)
			}

		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_DISPLAY"):
			let l = DisplayViewController()
			navigationController?.pushViewController(l, animated: true)
		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_APP_ICON"):
			let l = IconsListViewController()
			navigationController?.pushViewController(l, animated: true)

		case "TrollStore Engine Status":
			TrollStoreBridge.shared().ensureLdidInstalled { [weak self] ok, msg in
				let alert = UIAlertController(
					title: ok ? "TrollStore Engine Ready" : "TrollStore Engine",
					message: msg ?? (ok ? "trollstorehelper and ldid are available." : "Ensure FeatherTS was installed with TrollStore."),
					preferredStyle: .alert
				)
				alert.addAction(UIAlertAction(title: String.localized("OK"), style: .default))
				self?.present(alert, animated: true)
				self?.tableView.reloadData()
			}

		case "Install Method":
			Preferences.trollStoreInstallMethod = (Preferences.trollStoreInstallMethod == 1) ? 0 : 1
			tableView.reloadRows(at: [indexPath], with: .automatic)

		case "Refresh App Registrations":
			DispatchQueue.global(qos: .userInitiated).async {
				let res = TrollStoreBridge.shared().refreshAppRegistrations()
				DispatchQueue.main.async {
					let alert = UIAlertController(
						title: res.isSuccess ? "Refreshed" : "Refresh Failed",
						message: res.isSuccess ? "App registrations refreshed." : res.errorMessage,
						preferredStyle: .alert
					)
					alert.addAction(UIAlertAction(title: String.localized("OK"), style: .default))
					self.present(alert, animated: true)
				}
			}

		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_SIGN_OPTIONS"):
			let signingDataWrapper = SigningDataWrapper(signingOptions: UserDefaults.standard.signingOptions)
			let l = SigningsOptionViewController(signingDataWrapper: signingDataWrapper)
			navigationController?.pushViewController(l, animated: true)

		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_VIEW_LOGS"):
			let l = LogsViewController()
			navigationController?.pushViewController(l, animated: true)

		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_APPS_FOLDER"):
			openDirectory(named: "Apps")

		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_RESET"):
			self.resetOptionsAction()
		case String.localized("SETTINGS_VIEW_CONTROLLER_CELL_RESET_ALL"):
			self.resetAllAction()
		default:
			break
		}

		tableView.deselectRow(at: indexPath, animated: true)
	}
}

extension UITableViewCell {
	func setAccessoryIcon(with symbolName: String, tintColor: UIColor = .tertiaryLabel, renderingMode: UIImage.RenderingMode = .alwaysOriginal) {
		if let image = UIImage(systemName: symbolName)?.withTintColor(tintColor, renderingMode: renderingMode) {
			let imageView = UIImageView(image: image)
			self.accessoryView = imageView
		} else {
			self.accessoryView = nil
		}
	}
}

extension SettingsViewController {
	fileprivate func openDirectory(named directoryName: String) {
		let directoryURL = getDocumentsDirectory().appendingPathComponent(directoryName)
		let path = directoryURL.absoluteString.replacingOccurrences(of: "file://", with: "shareddocuments://")

		if let url = URL(string: path) {
			UIApplication.shared.open(url, options: [:]) { success in
				Debug.shared.log(message: success ? "File opened successfully." : "Failed to open file.")
			}
		}
	}
}
