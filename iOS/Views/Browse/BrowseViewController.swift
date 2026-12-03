//
//  BrowseViewController.swift
//  Valkyrie
//
//  Unified Browse tab aggregating apps across all added repositories with search,
//  horizontal repo filter pills, sort options, pull-to-refresh, direct TrollStore install,
//  and download-to-Library for modding.
//

import UIKit
import SwiftUI
import Nuke

final class BrowseViewController: UITableViewController {
	private enum BrowseSortMode {
		case recentlyUpdated
		case nameAZ
	}

	private struct BrowseAppItem {
		let app: StoreAppsData
		let repoName: String
		let repoIdentifier: String
		let sortDate: Date

		var latestDownloadURL: URL? {
			app.versions?.first?.downloadURL ?? app.downloadURL
		}

		var displayVersion: String {
			app.versions?.first?.version ?? app.version ?? "1.0"
		}

		var displayDescription: String {
			if let sub = app.subtitle, !sub.isEmpty { return sub }
			if let desc = app.localizedDescription, !desc.isEmpty { return desc }
			if let dev = app.developerName, !dev.isEmpty { return dev }
			return app.bundleIdentifier
		}
	}

	private var sources: [Source] = []
	private var allItems: [BrowseAppItem] = []
	private var filteredItems: [BrowseAppItem] = []
	private var repoNames: [String] = []
	private var selectedRepoFilter: String? = nil // nil == All
	private var sortMode: BrowseSortMode = .recentlyUpdated
	private var isLoading = false

	private var activeDownloads: [String: (downloader: AppDownload, progress: Double)] = [:]

	private let sourceGET = SourceGET()
	private let searchController = UISearchController(searchResultsController: nil)
	private let pillsScrollView = UIScrollView()
	private let pillsStackView = UIStackView()

	private static let isoFullFormatter: ISO8601DateFormatter = {
		let f = ISO8601DateFormatter()
		f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		return f
	}()

	private static let isoBasicFormatter: ISO8601DateFormatter = {
		let f = ISO8601DateFormatter()
		f.formatOptions = [.withInternetDateTime]
		return f
	}()

	private static let ymdFormatter: DateFormatter = {
		let f = DateFormatter()
		f.dateFormat = "yyyy-MM-dd"
		f.locale = Locale(identifier: "en_US_POSIX")
		return f
	}()

	init() {
		super.init(style: .plain)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override func viewDidLoad() {
		super.viewDidLoad()
		title = "Browse"
		navigationController?.navigationBar.prefersLargeTitles = true

		tableView.register(BrowseAppCell.self, forCellReuseIdentifier: BrowseAppCell.reuseId)
		tableView.rowHeight = 76
		tableView.keyboardDismissMode = .onDrag

		setupSearchController()
		setupSortMenu()
		setupFilterPillsHeader()

		let refresh = UIRefreshControl()
		refresh.addTarget(self, action: #selector(reloadAllRepos), for: .valueChanged)
		refreshControl = refresh

		NotificationCenter.default.addObserver(
			self,
			selector: #selector(handleSourcesUpdated),
			name: Notification.Name("sfetch"),
			object: nil
		)

		reloadAllRepos()
	}

	deinit {
		NotificationCenter.default.removeObserver(self)
	}

	override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)
		let currentSources = CoreDataManager.shared.getAZSources()
		if currentSources.count != sources.count {
			reloadAllRepos()
		}
	}

	private func setupSearchController() {
		searchController.searchResultsUpdater = self
		searchController.obscuresBackgroundDuringPresentation = false
		searchController.searchBar.placeholder = "Search apps, bundle IDs, descriptions..."
		navigationItem.searchController = searchController
		navigationItem.hidesSearchBarWhenScrolling = false
		definesPresentationContext = true
	}

	private func setupSortMenu() {
		let recentAction = UIAction(
			title: "Recently Updated",
			image: UIImage(systemName: "clock"),
			state: sortMode == .recentlyUpdated ? .on : .off
		) { [weak self] _ in
			self?.sortMode = .recentlyUpdated
			self?.setupSortMenu()
			self?.applyFiltersAndSort()
		}

		let nameAction = UIAction(
			title: "Name A–Z",
			image: UIImage(systemName: "textformat.abc"),
			state: sortMode == .nameAZ ? .on : .off
		) { [weak self] _ in
			self?.sortMode = .nameAZ
			self?.setupSortMenu()
			self?.applyFiltersAndSort()
		}

		let menu = UIMenu(title: "Sort Apps", children: [recentAction, nameAction])
		navigationItem.rightBarButtonItem = UIBarButtonItem(
			image: UIImage(systemName: "arrow.up.arrow.down.circle"),
			menu: menu
		)
	}

	private func setupFilterPillsHeader() {
		let container = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 50))
		container.backgroundColor = .clear

		pillsScrollView.translatesAutoresizingMaskIntoConstraints = false
		pillsScrollView.showsHorizontalScrollIndicator = false
		pillsScrollView.alwaysBounceHorizontal = true
		pillsScrollView.contentInset = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)

		pillsStackView.translatesAutoresizingMaskIntoConstraints = false
		pillsStackView.axis = .horizontal
		pillsStackView.spacing = 8
		pillsStackView.alignment = .center

		pillsScrollView.addSubview(pillsStackView)
		container.addSubview(pillsScrollView)

		NSLayoutConstraint.activate([
			pillsScrollView.topAnchor.constraint(equalTo: container.topAnchor),
			pillsScrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
			pillsScrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
			pillsScrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),

			pillsStackView.topAnchor.constraint(equalTo: pillsScrollView.topAnchor, constant: 6),
			pillsStackView.bottomAnchor.constraint(equalTo: pillsScrollView.bottomAnchor, constant: -6),
			pillsStackView.leadingAnchor.constraint(equalTo: pillsScrollView.leadingAnchor),
			pillsStackView.trailingAnchor.constraint(equalTo: pillsScrollView.trailingAnchor),
			pillsStackView.heightAnchor.constraint(equalToConstant: 36),
		])

		tableView.tableHeaderView = container
	}

	private func rebuildFilterPills() {
		pillsStackView.arrangedSubviews.forEach { $0.removeFromSuperview() }

		guard !repoNames.isEmpty else {
			tableView.tableHeaderView?.isHidden = true
			return
		}
		tableView.tableHeaderView?.isHidden = false

		let titles = ["All"] + repoNames
		for title in titles {
			let isSelected = (title == "All" && selectedRepoFilter == nil) || (selectedRepoFilter == title)
			let button = UIButton(type: .system)
			var config = UIButton.Configuration.filled()
			config.title = title
			config.cornerStyle = .capsule
			config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14)
			config.baseBackgroundColor = isSelected ? .tintColor : .secondarySystemFill
			config.baseForegroundColor = isSelected ? .white : .label
			config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
				var out = incoming
				out.font = UIFont.systemFont(ofSize: 13.5, weight: isSelected ? .semibold : .medium)
				return out
			}
			button.configuration = config
			button.accessibilityIdentifier = title
			button.addTarget(self, action: #selector(filterPillTapped(_:)), for: .touchUpInside)
			pillsStackView.addArrangedSubview(button)
		}
	}

	@objc private func filterPillTapped(_ sender: UIButton) {
		let tapped = sender.accessibilityIdentifier ?? "All"
		selectedRepoFilter = (tapped == "All") ? nil : tapped
		rebuildFilterPills()
		applyFiltersAndSort()
	}

	@objc private func handleSourcesUpdated() {
		reloadAllRepos()
	}

	@objc private func reloadAllRepos() {
		sources = CoreDataManager.shared.getAZSources()
		if sources.isEmpty {
			allItems = []
			filteredItems = []
			repoNames = []
			selectedRepoFilter = nil
			rebuildFilterPills()
			refreshControl?.endRefreshing()
			tableView.reloadData()
			updateBackgroundState()
			return
		}

		isLoading = true
		updateBackgroundState()

		let group = DispatchGroup()
		let lock = NSLock()
		var collected: [BrowseAppItem] = []
		var namesSet: [String] = []

		for source in sources {
			guard let url = source.sourceURL else { continue }
			let fallbackName = source.name ?? url.host ?? "Repository"
			let fallbackId = source.identifier ?? url.absoluteString

			group.enter()
			sourceGET.downloadURL(from: url) { [weak self] result in
				defer { group.leave() }
				guard let self = self else { return }
				guard case .success((let data, _)) = result,
					  case .success(let parsed) = self.sourceGET.parse(data: data) else {
					return
				}

				let repoDisplayName = parsed.name?.isEmpty == false ? parsed.name! : fallbackName
				let items = parsed.apps.map { app -> BrowseAppItem in
					let dateStr = app.versions?.first?.date ?? app.versionDate
					return BrowseAppItem(
						app: app,
						repoName: repoDisplayName,
						repoIdentifier: parsed.identifier.isEmpty ? fallbackId : parsed.identifier,
						sortDate: Self.parseDate(dateStr)
					)
				}

				lock.lock()
				collected.append(contentsOf: items)
				if !namesSet.contains(repoDisplayName) {
					namesSet.append(repoDisplayName)
				}
				lock.unlock()
			}
		}

		group.notify(queue: .main) { [weak self] in
			guard let self = self else { return }
			self.isLoading = false
			self.allItems = collected
			self.repoNames = namesSet.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
			if let selected = self.selectedRepoFilter, !self.repoNames.contains(selected) {
				self.selectedRepoFilter = nil
			}
			self.rebuildFilterPills()
			self.applyFiltersAndSort()
			self.refreshControl?.endRefreshing()
		}
	}

	private static func parseDate(_ raw: String?) -> Date {
		guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
			return Date.distantPast
		}
		if let d = isoFullFormatter.date(from: raw) { return d }
		if let d = isoBasicFormatter.date(from: raw) { return d }
		if let d = ymdFormatter.date(from: String(raw.prefix(10))) { return d }
		return Date.distantPast
	}

	private func applyFiltersAndSort() {
		let query = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

		var result = allItems
		if let repoFilter = selectedRepoFilter {
			result = result.filter { $0.repoName == repoFilter }
		}

		if !query.isEmpty {
			result = result.filter { item in
				item.app.name.localizedCaseInsensitiveContains(query)
					|| item.app.bundleIdentifier.localizedCaseInsensitiveContains(query)
					|| item.displayDescription.localizedCaseInsensitiveContains(query)
					|| item.repoName.localizedCaseInsensitiveContains(query)
			}
		}

		switch sortMode {
		case .recentlyUpdated:
			result.sort {
				if $0.sortDate != $1.sortDate {
					return $0.sortDate > $1.sortDate
				}
				return $0.app.name.localizedCaseInsensitiveCompare($1.app.name) == .orderedAscending
			}
		case .nameAZ:
			result.sort {
				$0.app.name.localizedCaseInsensitiveCompare($1.app.name) == .orderedAscending
			}
		}

		filteredItems = result
		tableView.reloadData()
		updateBackgroundState()
	}

	private func updateBackgroundState() {
		if sources.isEmpty {
			tableView.backgroundView = makeEmptyStateView(
				icon: "safari.fill",
				title: "No Repositories Added",
				message: "Add your favorite AltStore / ESign / Feather repositories to browse and install apps in one place.",
				buttonTitle: "Add Repository"
			)
			return
		}

		if isLoading && allItems.isEmpty {
			let spinner = UIActivityIndicatorView(style: .medium)
			spinner.startAnimating()
			tableView.backgroundView = spinner
			return
		}

		if filteredItems.isEmpty {
			tableView.backgroundView = makeEmptyStateView(
				icon: "magnifyingglass",
				title: "No Apps Found",
				message: "Try clearing your search query or switching the repository filter.",
				buttonTitle: nil
			)
			return
		}

		tableView.backgroundView = nil
	}

	private func makeEmptyStateView(icon: String, title: String, message: String, buttonTitle: String?) -> UIView {
		let container = UIView()
		let stack = UIStackView()
		stack.translatesAutoresizingMaskIntoConstraints = false
		stack.axis = .vertical
		stack.alignment = .center
		stack.spacing = 12

		let iv = UIImageView(image: UIImage(systemName: icon))
		iv.tintColor = .secondaryLabel
		iv.contentMode = .scaleAspectFit
		iv.translatesAutoresizingMaskIntoConstraints = false
		iv.widthAnchor.constraint(equalToConstant: 44).isActive = true
		iv.heightAnchor.constraint(equalToConstant: 44).isActive = true

		let titleLabel = UILabel()
		titleLabel.text = title
		titleLabel.font = .systemFont(ofSize: 18, weight: .semibold)
		titleLabel.textAlignment = .center

		let msgLabel = UILabel()
		msgLabel.text = message
		msgLabel.font = .systemFont(ofSize: 14)
		msgLabel.textColor = .secondaryLabel
		msgLabel.textAlignment = .center
		msgLabel.numberOfLines = 0

		stack.addArrangedSubview(iv)
		stack.addArrangedSubview(titleLabel)
		stack.addArrangedSubview(msgLabel)

		if let buttonTitle = buttonTitle {
			let btn = UIButton(type: .system)
			var cfg = UIButton.Configuration.filled()
			cfg.title = buttonTitle
			cfg.cornerStyle = .medium
			cfg.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 20)
			btn.configuration = cfg
			btn.addTarget(self, action: #selector(addRepositoryTapped), for: .touchUpInside)
			stack.addArrangedSubview(btn)
		}

		container.addSubview(stack)
		NSLayoutConstraint.activate([
			stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
			stack.centerYAnchor.constraint(equalTo: container.centerYAnchor, constant: -24),
			stack.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 32),
			stack.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -32),
		])
		return container
	}

	@objc private func addRepositoryTapped() {
		let repoView = RepoViewController(sources: sources)
		let hosting = UIHostingController(rootView: repoView)
		hosting.modalPresentationStyle = .formSheet
		if let sheet = hosting.presentationController as? UISheetPresentationController {
			sheet.detents = [.medium()]
		}
		present(hosting, animated: true)
	}

	// MARK: - TableView DataSource & Delegate

	override func numberOfSections(in tableView: UITableView) -> Int {
		return 1
	}

	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
		return filteredItems.count
	}

	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = tableView.dequeueReusableCell(withIdentifier: BrowseAppCell.reuseId, for: indexPath) as! BrowseAppCell
		let item = filteredItems[indexPath.row]
		let progress = activeDownloads[item.app.bundleIdentifier]?.progress
		cell.configure(
			name: item.app.name,
			subtitle: "v\(item.displayVersion) · \(item.repoName)",
			detail: item.displayDescription,
			iconURL: item.app.iconURL,
			downloadProgress: progress
		)
		return cell
	}

	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: true)
		let item = filteredItems[indexPath.row]
		presentAppActionSheet(for: item, indexPath: indexPath)
	}

	override func tableView(
		_ tableView: UITableView,
		contextMenuConfigurationForRowAt indexPath: IndexPath,
		point: CGPoint
	) -> UIContextMenuConfiguration? {
		let item = filteredItems[indexPath.row]
		guard let url = item.latestDownloadURL else { return nil }

		return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
			let directInstall = UIAction(title: "Direct Install (TrollStore)", image: UIImage(systemName: "bolt.circle.fill")) { _ in
				self?.downloadAndHandle(item: item, downloadURL: url, installDirectly: true)
			}
			let downloadLibrary = UIAction(title: "Download to Library (Mod)", image: UIImage(systemName: "arrow.down.circle")) { _ in
				self?.downloadAndHandle(item: item, downloadURL: url, installDirectly: false)
			}
			return UIMenu(title: item.app.name, children: [directInstall, downloadLibrary])
		}
	}

	// MARK: - Download & Install

	private func presentAppActionSheet(for item: BrowseAppItem, indexPath: IndexPath) {
		guard let latestURL = item.latestDownloadURL else { return }

		if activeDownloads[item.app.bundleIdentifier] != nil {
			let cancelSheet = UIAlertController(title: item.app.name, message: "Download in progress", preferredStyle: .actionSheet)
			cancelSheet.addAction(UIAlertAction(title: "Cancel Download", style: .destructive) { [weak self] _ in
				self?.activeDownloads[item.app.bundleIdentifier]?.downloader.cancelDownload()
				self?.activeDownloads.removeValue(forKey: item.app.bundleIdentifier)
				self?.tableView.reloadData()
			})
			cancelSheet.addAction(UIAlertAction(title: String.localized("CANCEL"), style: .cancel))
			if let popover = cancelSheet.popoverPresentationController, let cell = tableView.cellForRow(at: indexPath) {
				popover.sourceView = cell
				popover.sourceRect = cell.bounds
			}
			present(cancelSheet, animated: true)
			return
		}

		let sheet = UIAlertController(
			title: item.app.name,
			message: "v\(item.displayVersion) · \(item.repoName)\n\(item.app.bundleIdentifier)",
			preferredStyle: .actionSheet
		)

		sheet.addAction(UIAlertAction(title: "Direct Install (TrollStore)", style: .default) { [weak self] _ in
			self?.downloadAndHandle(item: item, downloadURL: latestURL, installDirectly: true)
		})

		sheet.addAction(UIAlertAction(title: "Download to Library (Mod / Inject)", style: .default) { [weak self] _ in
			self?.downloadAndHandle(item: item, downloadURL: latestURL, installDirectly: false)
		})

		if let versions = item.app.versions, versions.count > 1 {
			for version in versions.prefix(5) {
				sheet.addAction(UIAlertAction(title: "v\(version.version) → Library", style: .default) { [weak self] _ in
					self?.downloadAndHandle(item: item, downloadURL: version.downloadURL, installDirectly: false)
				})
			}
		}

		sheet.addAction(UIAlertAction(title: String.localized("CANCEL"), style: .cancel))

		if let popover = sheet.popoverPresentationController, let cell = tableView.cellForRow(at: indexPath) {
			popover.sourceView = cell
			popover.sourceRect = cell.bounds
		}
		present(sheet, animated: true)
	}

	private func downloadAndHandle(item: BrowseAppItem, downloadURL: URL, installDirectly: Bool) {
		let key = item.app.bundleIdentifier
		let downloader = AppDownload()
		downloader.dldelegate = self
		activeDownloads[key] = (downloader: downloader, progress: 0.01)
		reloadRowForBundleId(key)

		DispatchQueue(label: "Valkyrie.BrowseDL", qos: .userInitiated).async {
			downloader.downloadFile(url: downloadURL, appuuid: key) { [weak self] (uuid, filePath, error) in
				guard let self = self else { return }

				if let error = error {
					DispatchQueue.main.async {
						self.activeDownloads.removeValue(forKey: key)
						self.reloadRowForBundleId(key)
						Debug.shared.log(message: "Browse download failed: \(error.localizedDescription)", type: .error)
					}
					return
				}

				guard let uuid = uuid, let filePath = filePath else { return }

				if installDirectly {
					let archiveURL = URL(fileURLWithPath: filePath)
					DispatchQueue.main.async {
						self.activeDownloads.removeValue(forKey: key)
						self.reloadRowForBundleId(key)
						self.presentDirectInstall(archiveURL: archiveURL, appName: item.app.name, bundleId: key)
					}
					return
				}

				downloader.extractCompressedBundle(packageURL: filePath) { targetBundle, extractErr in
					if let extractErr = extractErr {
						DispatchQueue.main.async {
							self.activeDownloads.removeValue(forKey: key)
							self.reloadRowForBundleId(key)
							Debug.shared.log(message: "Browse extract failed: \(extractErr.localizedDescription)", type: .error)
						}
						return
					}

					if let targetBundle = targetBundle {
						downloader.addToApps(bundlePath: targetBundle, uuid: uuid, sourceLocation: item.repoName) { addErr in
							DispatchQueue.main.async {
								self.activeDownloads.removeValue(forKey: key)
								self.reloadRowForBundleId(key)
								if let addErr = addErr {
									Debug.shared.log(message: "Browse addToApps failed: \(addErr.localizedDescription)", type: .error)
								} else {
									NotificationCenter.default.post(name: Notification.Name("lfetch"), object: nil)
									Debug.shared.log(message: "Downloaded \(item.app.name) to Library.", type: .success)
								}
							}
						}
					}
				}
			}
		}
	}

	private func presentDirectInstall(archiveURL: URL, appName: String, bundleId: String) {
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
			let detent: UISheetPresentationController.Detent = ._detent(withIdentifier: "ValkyrieBrowseInstall", constant: 260.0)
			sheet.detents = [detent, .medium()]
			sheet.prefersGrabberVisible = true
		}
		present(hosting, animated: true)
	}

	private func reloadRowForBundleId(_ bundleId: String) {
		if let idx = filteredItems.firstIndex(where: { $0.app.bundleIdentifier == bundleId }) {
			let indexPath = IndexPath(row: idx, section: 0)
			if tableView.indexPathsForVisibleRows?.contains(indexPath) == true {
				tableView.reloadRows(at: [indexPath], with: .none)
			}
		}
	}
}

extension BrowseViewController: UISearchResultsUpdating {
	func updateSearchResults(for searchController: UISearchController) {
		applyFiltersAndSort()
	}
}

extension BrowseViewController: DownloadDelegate {
	func updateDownloadProgress(progress: Double, uuid: String) {
		DispatchQueue.main.async {
			guard var entry = self.activeDownloads[uuid] else { return }
			entry.progress = max(0.01, min(1.0, progress))
			self.activeDownloads[uuid] = entry
			self.reloadRowForBundleId(uuid)
		}
	}

	func stopDownload(uuid: String) {
		DispatchQueue.main.async {
			self.activeDownloads.removeValue(forKey: uuid)
			self.reloadRowForBundleId(uuid)
		}
	}
}

// MARK: - Cell

private final class BrowseAppCell: UITableViewCell {
	static let reuseId = "BrowseAppCell"
	private var imageTask: ImageTask?

	private let iconView: UIImageView = {
		let iv = UIImageView()
		iv.translatesAutoresizingMaskIntoConstraints = false
		iv.contentMode = .scaleAspectFill
		iv.layer.cornerRadius = 12
		iv.layer.cornerCurve = .continuous
		iv.clipsToBounds = true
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
		l.font = .systemFont(ofSize: 12.5, weight: .medium)
		l.textColor = .tintColor
		l.lineBreakMode = .byTruncatingTail
		return l
	}()

	private let detailLabel: UILabel = {
		let l = UILabel()
		l.translatesAutoresizingMaskIntoConstraints = false
		l.font = .systemFont(ofSize: 12.5)
		l.textColor = .secondaryLabel
		l.lineBreakMode = .byTruncatingTail
		return l
	}()

	private let actionBadge: UILabel = {
		let l = UILabel()
		l.translatesAutoresizingMaskIntoConstraints = false
		l.font = .systemFont(ofSize: 12.5, weight: .bold)
		l.textAlignment = .center
		l.layer.cornerRadius = 14
		l.clipsToBounds = true
		l.backgroundColor = .secondarySystemFill
		l.textColor = .tintColor
		return l
	}()

	override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
		super.init(style: style, reuseIdentifier: reuseIdentifier)

		contentView.addSubview(iconView)
		contentView.addSubview(titleLabel)
		contentView.addSubview(subtitleLabel)
		contentView.addSubview(detailLabel)
		contentView.addSubview(actionBadge)

		NSLayoutConstraint.activate([
			iconView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
			iconView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
			iconView.widthAnchor.constraint(equalToConstant: 52),
			iconView.heightAnchor.constraint(equalToConstant: 52),

			actionBadge.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
			actionBadge.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
			actionBadge.widthAnchor.constraint(equalToConstant: 64),
			actionBadge.heightAnchor.constraint(equalToConstant: 28),

			titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
			titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: actionBadge.leadingAnchor, constant: -10),
			titleLabel.topAnchor.constraint(equalTo: iconView.topAnchor, constant: 1),

			subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
			subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: actionBadge.leadingAnchor, constant: -10),
			subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 1),

			detailLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
			detailLabel.trailingAnchor.constraint(lessThanOrEqualTo: actionBadge.leadingAnchor, constant: -10),
			detailLabel.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 1),
		])
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override func prepareForReuse() {
		super.prepareForReuse()
		imageTask?.cancel()
		imageTask = nil
		iconView.image = nil
	}

	func configure(name: String, subtitle: String, detail: String, iconURL: URL?, downloadProgress: Double?) {
		titleLabel.text = name
		subtitleLabel.text = subtitle
		detailLabel.text = detail

		if let progress = downloadProgress {
			let pct = Int(progress * 100)
			actionBadge.text = "\(pct)%"
			actionBadge.backgroundColor = UIColor.tintColor.withAlphaComponent(0.18)
		} else {
			actionBadge.text = "GET"
			actionBadge.backgroundColor = .secondarySystemFill
		}

		iconView.image = UIImage(systemName: "app.fill")?.withTintColor(.tertiaryLabel, renderingMode: .alwaysOriginal)
		imageTask?.cancel()
		if let url = iconURL {
			imageTask = ImagePipeline.shared.loadImage(with: url) { [weak self] result in
				if case .success(let response) = result {
					DispatchQueue.main.async {
						self?.iconView.image = response.image
					}
				}
			}
		}
	}
}
