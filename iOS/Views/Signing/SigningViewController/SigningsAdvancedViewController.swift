//
//  SigningsAdvancedViewController.swift
//  Valkyrie
//

import UIKit
import UniformTypeIdentifiers

class SigningsAdvancedViewController: FRSITableViewCOntroller {
	private var toggleOptions: [TogglesOption]

	override init(signingDataWrapper: SigningDataWrapper, mainOptions: SigningMainDataWrapper) {
		self.toggleOptions = feather.toggleOptions(signingDataWrapper: signingDataWrapper)
		super.init(signingDataWrapper: signingDataWrapper, mainOptions: mainOptions)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override func viewDidLoad() {
		super.viewDidLoad()

		tableData = [
			[String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_SECTION_TITLE_APPEARENCE")],
			[String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_SECTION_TITLE_MINIMUM_APP_VERSION")],
			[
				"Enable JIT (get-task-allow)",
				"Disable Sandbox (no-sandbox)",
				"Custom Entitlements (.plist)",
			],
			toggleOptions.map { $0.title },
		]

		sectionTitles = [
			String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_SECTION_TITLE_APPEARENCE"),
			String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_SECTION_TITLE_MINIMUM_APP_VERSION"),
			"TrollStore Entitlements",
			String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_SECTION_TITLE_PROPERTIES"),
		]

		self.title = String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_SECTION_TITLE_PROPERTIES")
	}
}

extension SigningsAdvancedViewController {
	override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
		if section == 2 {
			return "Warning: Disabling Sandbox (no-sandbox) grants unrestricted filesystem access. Leave all options off to preserve the app's original entitlements untouched."
		}
		return nil
	}

	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let reuseIdentifier = "Cell"
		let cell = UITableViewCell(style: .value1, reuseIdentifier: reuseIdentifier)
		cell.accessoryType = .none
		cell.accessoryView = nil
		cell.selectionStyle = .none

		let cellText = tableData[indexPath.section][indexPath.row]
		cell.textLabel?.text = cellText

		switch indexPath.section {
		case 0:
			let forceLightDarkAppearence = TweakLibraryViewCell()
			forceLightDarkAppearence.selectionStyle = .none
			let currentIdx = mainOptions.mainOptions.forceLightDarkAppearenceString.firstIndex(of: signingDataWrapper.signingOptions.forceLightDarkAppearence) ?? 0
			forceLightDarkAppearence.configureSegmentedControl(
				with: mainOptions.mainOptions.forceLightDarkAppearenceString,
				selectedIndex: currentIdx
			)
			forceLightDarkAppearence.segmentedControl.addTarget(self, action: #selector(forceLightDarkAppearenceDidChange(_:)), for: .valueChanged)
			return forceLightDarkAppearence

		case 1:
			let forceMinimumVersion = TweakLibraryViewCell()
			forceMinimumVersion.selectionStyle = .none
			let currentIdx = mainOptions.mainOptions.forceMinimumVersionString.firstIndex(of: signingDataWrapper.signingOptions.forceMinimumVersion) ?? 0
			forceMinimumVersion.configureSegmentedControl(
				with: mainOptions.mainOptions.forceMinimumVersionString,
				selectedIndex: currentIdx
			)
			forceMinimumVersion.segmentedControl.addTarget(self, action: #selector(forceMinimumVersionDidChange(_:)), for: .valueChanged)
			return forceMinimumVersion

		case 2:
			switch indexPath.row {
			case 0:
				let toggle = UISwitch()
				toggle.isOn = mainOptions.mainOptions.enableJITEntitlement
				toggle.addTarget(self, action: #selector(jitEntitlementChanged(_:)), for: .valueChanged)
				cell.accessoryView = toggle
			case 1:
				let toggle = UISwitch()
				toggle.isOn = mainOptions.mainOptions.disableSandboxEntitlement
				toggle.onTintColor = .systemOrange
				toggle.addTarget(self, action: #selector(noSandboxEntitlementChanged(_:)), for: .valueChanged)
				cell.accessoryView = toggle
			case 2:
				cell.selectionStyle = .default
				cell.accessoryType = .disclosureIndicator
				cell.detailTextLabel?.text = customEntitlementsSummary()
			default:
				break
			}

		case 3:
			let toggleOption = toggleOptions[indexPath.row]
			cell.textLabel?.text = toggleOption.title
			let toggleSwitch = UISwitch()
			toggleSwitch.isOn = toggleOption.binding
			toggleSwitch.tag = indexPath.row
			toggleSwitch.addTarget(self, action: #selector(toggleOptionsSwitches(_:)), for: .valueChanged)
			cell.accessoryView = toggleSwitch

		default:
			break
		}

		return cell
	}

	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: true)
		if indexPath.section == 2 && indexPath.row == 2 {
			presentCustomEntitlementsMenu(from: indexPath)
		}
	}
}

extension SigningsAdvancedViewController: UIDocumentPickerDelegate {
	private func customEntitlementsSummary() -> String {
		let raw = mainOptions.mainOptions.customEntitlementsPlist.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !raw.isEmpty else { return "None" }
		if let data = raw.data(using: .utf8),
		   let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
			return "\(dict.count) keys"
		}
		return "Invalid XML"
	}

	private func presentCustomEntitlementsMenu(from indexPath: IndexPath) {
		let sheet = UIAlertController(
			title: "Custom Entitlements (.plist)",
			message: "Import a .plist file or paste/edit XML entitlements to merge into the app's main binary.",
			preferredStyle: .actionSheet
		)

		sheet.addAction(UIAlertAction(title: "Import .plist File", style: .default) { [weak self] _ in
			let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.propertyList, .xml, .plainText], asCopy: true)
			picker.delegate = self
			picker.allowsMultipleSelection = false
			self?.present(picker, animated: true)
		})

		sheet.addAction(UIAlertAction(title: "Paste / Edit XML Plist", style: .default) { [weak self] _ in
			self?.presentPlistEditor()
		})

		if !mainOptions.mainOptions.customEntitlementsPlist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
			sheet.addAction(UIAlertAction(title: "Clear Custom Entitlements", style: .destructive) { [weak self] _ in
				self?.mainOptions.mainOptions.customEntitlementsPlist = ""
				self?.tableView.reloadRows(at: [IndexPath(row: 2, section: 2)], with: .automatic)
			})
		}

		sheet.addAction(UIAlertAction(title: String.localized("CANCEL"), style: .cancel))

		if let popover = sheet.popoverPresentationController, let cell = tableView.cellForRow(at: indexPath) {
			popover.sourceView = cell
			popover.sourceRect = cell.bounds
		}
		present(sheet, animated: true)
	}

	private func presentPlistEditor() {
		let editor = EntitlementsPlistEditorViewController(
			initialText: mainOptions.mainOptions.customEntitlementsPlist
		) { [weak self] savedText in
			self?.mainOptions.mainOptions.customEntitlementsPlist = savedText
			self?.tableView.reloadRows(at: [IndexPath(row: 2, section: 2)], with: .automatic)
		}
		let nav = UINavigationController(rootViewController: editor)
		present(nav, animated: true)
	}

	func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
		guard let url = urls.first else { return }
		do {
			let data = try Data(contentsOf: url)
			guard let dict = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
				throw NSError(domain: "Valkyrie", code: 1, userInfo: [NSLocalizedDescriptionKey: "Selected file is not a valid plist dictionary."])
			}
			let xmlData = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
			if let xmlString = String(data: xmlData, encoding: .utf8) {
				mainOptions.mainOptions.customEntitlementsPlist = xmlString
				tableView.reloadRows(at: [IndexPath(row: 2, section: 2)], with: .automatic)
			}
		} catch {
			let alert = UIAlertController(title: "Invalid Plist", message: error.localizedDescription, preferredStyle: .alert)
			alert.addAction(UIAlertAction(title: String.localized("OK"), style: .default))
			present(alert, animated: true)
		}
	}

	@objc private func jitEntitlementChanged(_ sender: UISwitch) {
		mainOptions.mainOptions.enableJITEntitlement = sender.isOn
	}

	@objc private func noSandboxEntitlementChanged(_ sender: UISwitch) {
		mainOptions.mainOptions.disableSandboxEntitlement = sender.isOn
	}

	@objc private func forceLightDarkAppearenceDidChange(_ sender: UISegmentedControl) {
		signingDataWrapper.signingOptions.forceLightDarkAppearence =
			mainOptions.mainOptions.forceLightDarkAppearenceString[sender.selectedSegmentIndex]
	}

	@objc private func forceMinimumVersionDidChange(_ sender: UISegmentedControl) {
		signingDataWrapper.signingOptions.forceMinimumVersion =
			mainOptions.mainOptions.forceMinimumVersionString[sender.selectedSegmentIndex]
	}

	@objc func toggleOptionsSwitches(_ sender: UISwitch) {
		switch sender.tag {
		case 0:
			signingDataWrapper.signingOptions.removePlugins = sender.isOn
		case 1:
			signingDataWrapper.signingOptions.forceFileSharing = sender.isOn
		case 2:
			signingDataWrapper.signingOptions.removeSupportedDevices = sender.isOn
		case 3:
			signingDataWrapper.signingOptions.removeURLScheme = sender.isOn
		case 4:
			signingDataWrapper.signingOptions.forceProMotion = sender.isOn
		case 5:
			signingDataWrapper.signingOptions.forceGameMode = sender.isOn
		case 6:
			signingDataWrapper.signingOptions.forceForceFullScreen = sender.isOn
		case 7:
			signingDataWrapper.signingOptions.forceiTunesFileSharing = sender.isOn
		case 8:
			signingDataWrapper.signingOptions.forceTryToLocalize = sender.isOn
		case 9:
			signingDataWrapper.signingOptions.removeProvisioningFile = sender.isOn
		case 10:
			signingDataWrapper.signingOptions.removeWatchPlaceHolder = sender.isOn
		default:
			break
		}
	}
}

private final class EntitlementsPlistEditorViewController: UIViewController {
	private let initialText: String
	private let onSave: (String) -> Void

	private let textView: UITextView = {
		let tv = UITextView()
		tv.translatesAutoresizingMaskIntoConstraints = false
		tv.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
		tv.autocapitalizationType = .none
		tv.autocorrectionType = .no
		tv.smartQuotesType = .no
		tv.smartDashesType = .no
		tv.backgroundColor = .secondarySystemBackground
		tv.layer.cornerRadius = 10
		tv.textContainerInset = UIEdgeInsets(top: 12, left: 10, bottom: 12, right: 10)
		return tv
	}()

	init(initialText: String, onSave: @escaping (String) -> Void) {
		self.initialText = initialText
		self.onSave = onSave
		super.init(nibName: nil, bundle: nil)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override func viewDidLoad() {
		super.viewDidLoad()
		view.backgroundColor = .systemBackground
		title = "Custom Entitlements"

		navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped))
		navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .save, target: self, action: #selector(saveTapped))

		if initialText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
			textView.text = """
			<?xml version="1.0" encoding="UTF-8"?>
			<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
			<plist version="1.0">
			<dict>
			\t<!-- Add custom keys here -->
			</dict>
			</plist>
			"""
		} else {
			textView.text = initialText
		}

		view.addSubview(textView)
		NSLayoutConstraint.activate([
			textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
			textView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
			textView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
			textView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
		])
	}

	@objc private func cancelTapped() {
		dismiss(animated: true)
	}

	@objc private func saveTapped() {
		let trimmed = textView.text.trimmingCharacters(in: .whitespacesAndNewlines)
		if trimmed.isEmpty {
			onSave("")
			dismiss(animated: true)
			return
		}
		guard let data = trimmed.data(using: .utf8),
			  let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
			let alert = UIAlertController(
				title: "Invalid XML Plist",
				message: "Please ensure the entitlements text is a valid XML <dict> property list.",
				preferredStyle: .alert
			)
			alert.addAction(UIAlertAction(title: String.localized("OK"), style: .default))
			present(alert, animated: true)
			return
		}
		onSave(dict.isEmpty ? "" : trimmed)
		dismiss(animated: true)
	}
}
