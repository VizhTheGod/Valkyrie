//
//  SigningsOptionViewController.swift
//  FeatherTS
//

import CoreData
import UIKit

struct TogglesOption {
	let title: String
	let footer: String?
	var binding: Bool
}

func toggleOptions(signingDataWrapper: SigningDataWrapper) -> [TogglesOption] {
	return [
		TogglesOption(
			title: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_PLUGINS"),
			footer: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_PLUGINS_DESCRIPTION"),
			binding: signingDataWrapper.signingOptions.removePlugins
		),
		TogglesOption(
			title: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_ALLOW_BROWSING_DOCUMENTS"),
			footer: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_ALLOW_BROWSING_DOCUMENTS_DESCRIPTION"),
			binding: signingDataWrapper.signingOptions.forceFileSharing
		),
		TogglesOption(
			title: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_UISUPPORTEDDEVICES"),
			footer: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_UISUPPORTEDDEVICES_DESCRIPTION"),
			binding: signingDataWrapper.signingOptions.removeSupportedDevices
		),
		TogglesOption(
			title: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_URLSCHEME"),
			footer: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_URLSCHEME_DESCRIPTION"),
			binding: signingDataWrapper.signingOptions.removeURLScheme
		),
		TogglesOption(
			title: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_FORCE_PRO_MOTION"),
			footer: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_FORCE_PRO_MOTION_DESCRIPTION"),
			binding: signingDataWrapper.signingOptions.forceProMotion
		),
		TogglesOption(
			title: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_FORCE_GAME_MODE"),
			footer: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_FORCE_GAME_MODE_DESCRIPTION"),
			binding: signingDataWrapper.signingOptions.forceGameMode
		),
		TogglesOption(
			title: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_FORCE_FULLSCREEN"),
			footer: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_FORCE_FULLSCREEN_DESCRIPTION"),
			binding: signingDataWrapper.signingOptions.forceForceFullScreen
		),
		TogglesOption(
			title: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_ALLOW_ITUNES_SHARING"),
			footer: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_ALLOW_ITUNES_SHARING_DESCRIPTION"),
			binding: signingDataWrapper.signingOptions.forceiTunesFileSharing
		),
		TogglesOption(
			title: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_FORCELOCALIZATIONS"),
			footer: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_FORCELOCALIZATIONS_DESCRIPTION"),
			binding: signingDataWrapper.signingOptions.forceTryToLocalize
		),
		TogglesOption(
			title: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_PROVISIONING"),
			footer: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_PROVISIONING_DESCRIPTION"),
			binding: signingDataWrapper.signingOptions.removeProvisioningFile
		),
		TogglesOption(
			title: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_DELETE_PLACEHOLDER_WATCH_APP"),
			footer: String.localized("APP_SIGNING_INPUT_VIEW_CONTROLLER_REMOVE_DELETE_PLACEHOLDER_WATCH_APP_DESCRIPTION"),
			binding: signingDataWrapper.signingOptions.removeWatchPlaceHolder
		),
	]
}

class SigningsOptionViewController: UITableViewController {

	private var application: NSManagedObject?
	private var appsViewController: LibraryViewController?
	var signingDataWrapper: SigningDataWrapper

	private var toggleOptions: [TogglesOption]

	init(signingDataWrapper: SigningDataWrapper, application: NSManagedObject? = nil, appsViewController: LibraryViewController? = nil) {
		self.signingDataWrapper = signingDataWrapper
		self.application = application
		self.appsViewController = appsViewController
		self.toggleOptions = feather.toggleOptions(signingDataWrapper: signingDataWrapper)
		super.init(style: .insetGrouped)

		NotificationCenter.default.addObserver(self, selector: #selector(save), name: Notification.Name("saveOptions"), object: nil)
	}

	deinit {
		NotificationCenter.default.removeObserver(self, name: Notification.Name("saveOptions"), object: nil)
	}

	@objc func save() {
		self.saveOptions()
	}

	func saveOptions() {
		UserDefaults.standard.signingOptions = signingDataWrapper.signingOptions
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override func viewDidLoad() {
		super.viewDidLoad()
		setupViews()
		setupNavigation()
	}

	fileprivate func setupViews() {
		tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
	}

	fileprivate func setupNavigation() {
		self.navigationItem.largeTitleDisplayMode = .never
		self.title = String.localized("APP_SIGNING_VIEW_CONTROLLER_CELL_SIGNING_OPTIONS_TITLE")
	}

	@objc func toggleOptionsSwitches(_ sender: UISwitch) {
		switch sender.tag {
		case 1:
			signingDataWrapper.signingOptions.installAfterSigned = sender.isOn
		case 2:
			signingDataWrapper.signingOptions.immediatelyInstallFromSource = sender.isOn
		case 4:
			signingDataWrapper.signingOptions.removePlugins = sender.isOn
		case 5:
			signingDataWrapper.signingOptions.forceFileSharing = sender.isOn
		case 6:
			signingDataWrapper.signingOptions.removeSupportedDevices = sender.isOn
		case 7:
			signingDataWrapper.signingOptions.removeURLScheme = sender.isOn
		case 8:
			signingDataWrapper.signingOptions.forceProMotion = sender.isOn
		case 9:
			signingDataWrapper.signingOptions.forceGameMode = sender.isOn
		case 10:
			signingDataWrapper.signingOptions.forceForceFullScreen = sender.isOn
		case 11:
			signingDataWrapper.signingOptions.forceiTunesFileSharing = sender.isOn
		case 12:
			signingDataWrapper.signingOptions.forceTryToLocalize = sender.isOn
		case 13:
			signingDataWrapper.signingOptions.removeProvisioningFile = sender.isOn
		case 14:
			signingDataWrapper.signingOptions.removeWatchPlaceHolder = sender.isOn
		default:
			break
		}

		saveOptions()
	}
}

extension SigningsOptionViewController {

	override func numberOfSections(in tableView: UITableView) -> Int {
		return 1 + toggleOptions.count
	}

	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch section {
		case 0: return 4
		default: return 1
		}
	}

	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(withIdentifier: "cell") ?? UITableViewCell(style: .default, reuseIdentifier: "cell")
		cell.textLabel?.textColor = .label
		cell.accessoryView = nil
		cell.accessoryType = .none

		switch [indexPath.section, indexPath.row] {
		case [0, 0]:
			cell.textLabel?.text = String.localized("APP_SIGNING_VIEW_CONTROLLER_CELL_SIGNING_OPTIONS_IDENTIFIERS")
			cell.accessoryType = .disclosureIndicator
			cell.selectionStyle = .default
		case [0, 1]:
			cell.textLabel?.text = String.localized("APP_SIGNING_VIEW_CONTROLLER_CELL_SIGNING_OPTIONS_DISPLAYNAMES")
			cell.accessoryType = .disclosureIndicator
			cell.selectionStyle = .default
		case [0, 2]:
			let toggleSwitch = UISwitch()
			cell.textLabel?.text = String.localized("APP_SIGNING_VIEW_CONTROLLER_CELL_SIGNING_OPTIONS_INSTALLAFTERSIGNED")
			toggleSwitch.isOn = signingDataWrapper.signingOptions.installAfterSigned
			toggleSwitch.tag = 1
			toggleSwitch.addTarget(self, action: #selector(toggleOptionsSwitches(_:)), for: .valueChanged)
			cell.accessoryView = toggleSwitch
			cell.selectionStyle = .none
		case [0, 3]:
			let toggleSwitch = UISwitch()
			cell.textLabel?.text = String.localized("APP_SIGNING_VIEW_CONTROLLER_CELL_SIGNING_OPTIONS_IMMEDIATELY_INSTALL_FROM_SOURCE")
			toggleSwitch.isOn = signingDataWrapper.signingOptions.immediatelyInstallFromSource
			toggleSwitch.tag = 2
			toggleSwitch.addTarget(self, action: #selector(toggleOptionsSwitches(_:)), for: .valueChanged)
			cell.accessoryView = toggleSwitch
			cell.selectionStyle = .none
		default:
			let toggleIndex = indexPath.section - 1
			if toggleIndex >= 0 && toggleIndex < toggleOptions.count {
				let toggleOption = toggleOptions[toggleIndex]
				cell.textLabel?.text = toggleOption.title

				let toggleSwitch = UISwitch()
				toggleSwitch.isOn = toggleOption.binding
				toggleSwitch.tag = toggleIndex + 4
				toggleSwitch.addTarget(self, action: #selector(toggleOptionsSwitches(_:)), for: .valueChanged)
				cell.accessoryView = toggleSwitch
				cell.selectionStyle = .none
			}
		}

		return cell
	}

	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: true)

		switch [indexPath.section, indexPath.row] {
		case [0, 0]:
			let l = IdentifiersViewController(signingDataWrapper: signingDataWrapper, mode: .bundleId)
			navigationController?.pushViewController(l, animated: true)
		case [0, 1]:
			let l = IdentifiersViewController(signingDataWrapper: signingDataWrapper, mode: .displayName)
			navigationController?.pushViewController(l, animated: true)
		default:
			break
		}
	}

	override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
		let toggleIndex = section - 1
		if toggleIndex >= 0 && toggleIndex < toggleOptions.count {
			return toggleOptions[toggleIndex].footer
		}
		return nil
	}
}
