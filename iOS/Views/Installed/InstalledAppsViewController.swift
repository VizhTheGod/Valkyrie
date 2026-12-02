//
//  InstalledAppsViewController.swift
//  FeatherTS
//
//  Manage all TrollStore-installed apps directly inside FeatherTS:
//  Open, Enable JIT, Switch Registration (User <-> System), and Uninstall.
//

import UIKit

final class InstalledAppsViewController: UITableViewController {
	private var apps: [TSInstalledAppInfo] = []
	private var filteredApps: [TSInstalledAppInfo] = []
	private let searchController = UISearchController(searchResultsController: nil)

	private var isFiltering: Bool {
		return searchController.isActive && !(searchController.searchBar.text?.isEmpty ?? true)
	}

	init() {
		super.init(style: .insetGrouped)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override func viewDidLoad() {
		super.viewDidLoad()
		title = "Installed"
		navigationController?.navigationBar.prefersLargeTitles = true

		tableView.register(InstalledAppCell.self, forCellReuseIdentifier: InstalledAppCell.reuseId)
		tableView.rowHeight = 68

		let refresh = UIRefreshControl()
		refresh.addTarget(self, action: #selector(reloadApps), for: .valueChanged)
		refreshControl = refresh

		searchController.searchResultsUpdater = self
		searchController.obscuresBackgroundDuringPresentation = false
		searchController.searchBar.placeholder = "Search Installed Apps"
		navigationItem.searchController = searchController
		definesPresentationContext = true

		navigationItem.rightBarButtonItem = UIBarButtonItem(
			image: UIImage(systemName: "arrow.clockwise"),
			style: .plain,
			target: self,
			action: #selector(refreshRegistrationsTapped)
		)

		NotificationCenter.default.addObserver(
			self,
			selector: #selector(reloadApps),
			name: .TSTrollStoreApplicationsChanged,
			object: nil
		)

		reloadApps()
	}

	deinit {
		NotificationCenter.default.removeObserver(self)
	}

	override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)
		reloadApps()
	}

	@objc private func reloadApps() {
		DispatchQueue.global(qos: .userInitiated).async {
			let list = TrollStoreBridge.shared().listInstalledApps()
			DispatchQueue.main.async {
				self.apps = list
				self.applySearchFilter()
				self.tableView.reloadData()
				self.refreshControl?.endRefreshing()
				self.updateEmptyBackground()
			}
		}
	}

	private func applySearchFilter() {
		guard let query = searchController.searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines),
			  !query.isEmpty else {
			filteredApps = apps
			return
		}
		filteredApps = apps.filter {
			$0.name.localizedCaseInsensitiveContains(query) ||
			$0.bundleId.localizedCaseInsensitiveContains(query)
		}
	}

	private func updateEmptyBackground() {
		let displayed = isFiltering ? filteredApps : apps
		if displayed.isEmpty {
			let label = UILabel()
			label.text = isFiltering
				? "No matching apps."
				: "No TrollStore apps found.\nInstall an .ipa or .tipa from Sources or Library."
			label.textColor = .secondaryLabel
			label.textAlignment = .center
			label.numberOfLines = 0
			label.font = .preferredFont(forTextStyle: .callout)
			tableView.backgroundView = label
		} else {
			tableView.backgroundView = nil
		}
	}

	@objc private func refreshRegistrationsTapped() {
		let loader = presentLoader()
		present(loader, animated: true)
		DispatchQueue.global(qos: .userInitiated).async {
			let res = TrollStoreBridge.shared().refreshAppRegistrations()
			DispatchQueue.main.async {
				loader.dismiss(animated: true) {
					self.reloadApps()
					if !res.isSuccess {
						self.presentResultAlert(title: "Refresh Failed", result: res)
					}
				}
			}
		}
	}

	// MARK: - TableView DataSource & Delegate

	override func numberOfSections(in tableView: UITableView) -> Int {
		return 1
	}

	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		return isFiltering ? filteredApps.count : apps.count
	}

	override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
		let count = isFiltering ? filteredApps.count : apps.count
		return count > 0 ? "TrollStore Apps (\(count))" : nil
	}

	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(withIdentifier: InstalledAppCell.reuseId, for: indexPath) as! InstalledAppCell
		let app = isFiltering ? filteredApps[indexPath.row] : apps[indexPath.row]
		cell.configure(with: app)
		return cell
	}

	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: true)
		let app = isFiltering ? filteredApps[indexPath.row] : apps[indexPath.row]
		presentActionSheet(for: app, sourceIndexPath: indexPath)
	}

	override func tableView(
		_ tableView: UITableView,
		trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
	) -> UISwipeActionsConfiguration? {
		let app = isFiltering ? filteredApps[indexPath.row] : apps[indexPath.row]

		let uninstall = UIContextualAction(style: .destructive, title: "Uninstall") { [weak self] _, _, done in
			self?.confirmUninstall(app)
			done(true)
		}
		uninstall.image = UIImage(systemName: "trash")

		let jit = UIContextualAction(style: .normal, title: "JIT") { [weak self] _, _, done in
			self?.enableJIT(for: app)
			done(true)
		}
		jit.backgroundColor = .systemIndigo
		jit.image = UIImage(systemName: "bolt.fill")

		return UISwipeActionsConfiguration(actions: [uninstall, jit])
	}

	override func tableView(
		_ tableView: UITableView,
		contextMenuConfigurationForRowAt indexPath: IndexPath,
		point: CGPoint
	) -> UIContextMenuConfiguration? {
		let app = isFiltering ? filteredApps[indexPath.row] : apps[indexPath.row]
		let nextState = app.isSystemRegistered ? "User" : "System"

		return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
			let openAction = UIAction(title: "Open", image: UIImage(systemName: "arrow.up.forward.app")) { _ in
				_ = TrollStoreBridge.shared().openApp(withBundleID: app.bundleId)
			}
			let jitAction = UIAction(title: "Enable JIT", image: UIImage(systemName: "bolt.fill")) { _ in
				self?.enableJIT(for: app)
			}
			let switchState = UIAction(title: "Switch to \(nextState)", image: UIImage(systemName: "arrow.left.arrow.right")) { _ in
				self?.switchRegistration(for: app, to: nextState)
			}
			let uninstall = UIAction(title: "Uninstall", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
				self?.confirmUninstall(app)
			}
			return UIMenu(title: app.name, children: [openAction, jitAction, switchState, uninstall])
		}
	}

	// MARK: - Actions

	private func presentActionSheet(for app: TSInstalledAppInfo, sourceIndexPath: IndexPath) {
		let nextState = app.isSystemRegistered ? "User" : "System"
		let sheet = UIAlertController(
			title: app.name,
			message: "\(app.bundleId) • v\(app.version) • \(app.registrationState)",
			preferredStyle: .actionSheet
		)

		sheet.addAction(UIAlertAction(title: "Open App", style: .default) { _ in
			_ = TrollStoreBridge.shared().openApp(withBundleID: app.bundleId)
		})

		sheet.addAction(UIAlertAction(title: "Enable JIT", style: .default) { [weak self] _ in
			self?.enableJIT(for: app)
		})

		sheet.addAction(UIAlertAction(title: "Switch Registration to \(nextState)", style: .default) { [weak self] _ in
			self?.switchRegistration(for: app, to: nextState)
		})

		sheet.addAction(UIAlertAction(title: "Uninstall App", style: .destructive) { [weak self] _ in
			self?.confirmUninstall(app)
		})

		sheet.addAction(UIAlertAction(title: String.localized("CANCEL"), style: .cancel))

		if let popover = sheet.popoverPresentationController,
		   let cell = tableView.cellForRow(at: sourceIndexPath) {
			popover.sourceView = cell
			popover.sourceRect = cell.bounds
		}
		present(sheet, animated: true)
	}

	private func enableJIT(for app: TSInstalledAppInfo) {
		let loader = presentLoader()
		present(loader, animated: true)
		DispatchQueue.global(qos: .userInitiated).async {
			let res = TrollStoreBridge.shared().enableJIT(forBundleID: app.bundleId)
			DispatchQueue.main.async {
				loader.dismiss(animated: true) {
					if res.isSuccess {
						let ok = UIAlertController(
							title: "JIT Enabled",
							message: "Enabled JIT for \(app.name).",
							preferredStyle: .alert
						)
						ok.addAction(UIAlertAction(title: "Open App", style: .default) { _ in
							_ = TrollStoreBridge.shared().openApp(withBundleID: app.bundleId)
						})
						ok.addAction(UIAlertAction(title: String.localized("OK"), style: .cancel))
						self.present(ok, animated: true)
					} else {
						self.presentResultAlert(title: "Enable JIT Failed", result: res)
					}
				}
			}
		}
	}

	private func switchRegistration(for app: TSInstalledAppInfo, to newState: String) {
		let loader = presentLoader()
		present(loader, animated: true)
		DispatchQueue.global(qos: .userInitiated).async {
			let res = TrollStoreBridge.shared().modifyRegistration(atAppPath: app.appPath, state: newState)
			DispatchQueue.main.async {
				loader.dismiss(animated: true) {
					self.reloadApps()
					if !res.isSuccess {
						self.presentResultAlert(title: "Registration Switch Failed", result: res)
					}
				}
			}
		}
	}

	private func confirmUninstall(_ app: TSInstalledAppInfo) {
		let alert = UIAlertController(
			title: "Uninstall \(app.name)?",
			message: "This will remove \(app.bundleId) from your device.",
			preferredStyle: .alert
		)
		alert.addAction(UIAlertAction(title: "Uninstall", style: .destructive) { [weak self] _ in
			self?.performUninstall(app)
		})
		alert.addAction(UIAlertAction(title: String.localized("CANCEL"), style: .cancel))
		present(alert, animated: true)
	}

	private func performUninstall(_ app: TSInstalledAppInfo) {
		let loader = presentLoader()
		present(loader, animated: true)
		DispatchQueue.global(qos: .userInitiated).async {
			let useCustom = (Preferences.trollStoreInstallMethod == 1)
			let res = TrollStoreBridge.shared().uninstallApp(withBundleID: app.bundleId, customMethod: useCustom)
			DispatchQueue.main.async {
				loader.dismiss(animated: true) {
					self.reloadApps()
					if !res.isSuccess {
						self.presentResultAlert(title: "Uninstall Failed", result: res)
					}
				}
			}
		}
	}

	private func presentResultAlert(title: String, result: TSBridgeResult) {
		let alert = UIAlertController(
			title: title,
			message: "Code \(result.exitCode): \(result.errorMessage)",
			preferredStyle: .alert
		)
		alert.addAction(UIAlertAction(title: "Copy Log", style: .default) { _ in
			UIPasteboard.general.string = result.combinedLog
		})
		alert.addAction(UIAlertAction(title: String.localized("OK"), style: .cancel))
		present(alert, animated: true)
	}
}

extension InstalledAppsViewController: UISearchResultsUpdating {
	func updateSearchResults(for searchController: UISearchController) {
		applySearchFilter()
		tableView.reloadData()
		updateEmptyBackground()
	}
}

// MARK: - Cell

private final class InstalledAppCell: UITableViewCell {
	static let reuseId = "InstalledAppCell"

	private let iconView: UIImageView = {
		let iv = UIImageView()
		iv.translatesAutoresizingMaskIntoConstraints = false
		iv.contentMode = .scaleAspectFill
		iv.layer.cornerRadius = 11
		iv.layer.masksToBounds = true
		iv.backgroundColor = .secondarySystemFill
		return iv
	}()

	private let titleLabel: UILabel = {
		let l = UILabel()
		l.translatesAutoresizingMaskIntoConstraints = false
		l.font = .systemFont(ofSize: 16, weight: .semibold)
		l.lineBreakMode = .byTruncatingTail
		return l
	}()

	private let subtitleLabel: UILabel = {
		let l = UILabel()
		l.translatesAutoresizingMaskIntoConstraints = false
		l.font = .systemFont(ofSize: 12.5)
		l.textColor = .secondaryLabel
		l.lineBreakMode = .byTruncatingMiddle
		return l
	}()

	private let stateBadge: UILabel = {
		let l = UILabel()
		l.translatesAutoresizingMaskIntoConstraints = false
		l.font = .systemFont(ofSize: 11, weight: .semibold)
		l.textAlignment = .center
		l.layer.cornerRadius = 6
		l.layer.masksToBounds = true
		return l
	}()

	override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
		super.init(style: style, reuseIdentifier: reuseIdentifier)
		accessoryType = .disclosureIndicator

		contentView.addSubview(iconView)
		contentView.addSubview(titleLabel)
		contentView.addSubview(subtitleLabel)
		contentView.addSubview(stateBadge)

		NSLayoutConstraint.activate([
			iconView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
			iconView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
			iconView.widthAnchor.constraint(equalToConstant: 46),
			iconView.heightAnchor.constraint(equalToConstant: 46),

			stateBadge.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
			stateBadge.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
			stateBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 52),
			stateBadge.heightAnchor.constraint(equalToConstant: 22),

			titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
			titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: stateBadge.leadingAnchor, constant: -8),
			titleLabel.topAnchor.constraint(equalTo: iconView.topAnchor, constant: 3),

			subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
			subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: stateBadge.leadingAnchor, constant: -8),
			subtitleLabel.bottomAnchor.constraint(equalTo: iconView.bottomAnchor, constant: -3),
		])
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	func configure(with app: TSInstalledAppInfo) {
		titleLabel.text = app.name
		subtitleLabel.text = "v\(app.version) • \(app.bundleId)"

		if let path = app.iconPath, let img = UIImage(contentsOfFile: path) {
			iconView.image = img
		} else {
			iconView.image = UIImage(systemName: "app.fill")?.withTintColor(.tintColor, renderingMode: .alwaysOriginal)
		}

		stateBadge.text = "  \(app.registrationState)  "
		if app.isSystemRegistered {
			stateBadge.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.16)
			stateBadge.textColor = .systemBlue
		} else {
			stateBadge.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.16)
			stateBadge.textColor = .systemOrange
		}
	}
}
