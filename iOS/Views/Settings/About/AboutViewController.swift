//
//  AboutViewController.swift
//  Valkyrie
//

import UIKit

class AboutViewController: FRSTableViewController {
	private let creditsEntries: [ValkyrieCreditEntry] = [
		ValkyrieCreditEntry(
			displayName: "@vizh",
			githubUsername: "VizhTheGod",
			role: "TrollStore Port & Maintainer"
		),
		ValkyrieCreditEntry(
			displayName: "Claration",
			githubUsername: "claration",
			role: "Original Feather Creator"
		),
		ValkyrieCreditEntry(
			displayName: "Nyasami",
			githubUsername: "Nyasami",
			role: "Main Contributor"
		),
	]

	private let upstreamEntries: [ValkyrieCreditEntry] = [
		ValkyrieCreditEntry(
			displayName: "opa334",
			githubUsername: "opa334",
			role: "TrollStore & ChOma"
		),
	]

	private var licenseFiles: [(displayName: String, fileName: String)] = []

	override func viewDidLoad() {
		super.viewDidLoad()

		loadAcknowledgements()

		tableData = [
			["Header"],
			creditsEntries.map { $0.displayName },
			upstreamEntries.map { $0.displayName },
			licenseFiles.map { $0.displayName },
		]

		sectionTitles = [
			"",
			String.localized("ABOUT_VIEW_CONTROLLER_SECTION_TITLE_CREDITS"),
			"Upstream / Based On",
			String.localized("ABOUT_VIEW_CONTROLLER_SECTION_TITLE_ACKNOWLEDGEMENTS"),
		]

		tableView.register(ValkyrieCreditCell.self, forCellReuseIdentifier: ValkyrieCreditCell.reuseId)
		setupNavigation()
	}

	private func setupNavigation() {
		self.title = "About"
		self.navigationItem.rightBarButtonItem = UIBarButtonItem(
			barButtonSystemItem: .action,
			target: self,
			action: #selector(shareButtonTapped)
		)
	}

	private func loadAcknowledgements() {
		guard let mdFiles = try? FileManager.default.contentsOfDirectory(atPath: Bundle.main.bundlePath)
			.filter({ $0.hasSuffix(".md") }) else {
			return
		}

		licenseFiles = mdFiles
			.map { file in
				let cleanName = String(file.dropLast(3)).replacingOccurrences(of: "_", with: " ")
				return (displayName: cleanName, fileName: file)
			}
			.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
	}

	@objc func shareButtonTapped() {
		let shareText = "Valkyrie — All-in-One TrollStore Signer & App Manager (https://github.com/VizhTheGod)"
		let activityViewController = UIActivityViewController(activityItems: [shareText], applicationActivities: nil)

		if let popoverController = activityViewController.popoverPresentationController {
			popoverController.sourceView = self.view
			popoverController.sourceRect = self.view.bounds
			popoverController.permittedArrowDirections = []
		}

		present(activityViewController, animated: true, completion: nil)
	}
}

extension AboutViewController {
	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		switch indexPath.section {
		case 0:
			let cell = HeaderTableViewCell()
			let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
			let buildVersion = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
			let versionString = "Version \(appVersion) (Build \(buildVersion))"
			cell.configure(withTitle: "Valkyrie", versionString: versionString)
			return cell

		case 1:
			let cell = tableView.dequeueReusableCell(withIdentifier: ValkyrieCreditCell.reuseId, for: indexPath) as! ValkyrieCreditCell
			cell.configure(with: creditsEntries[indexPath.row])
			return cell

		case 2:
			let cell = tableView.dequeueReusableCell(withIdentifier: ValkyrieCreditCell.reuseId, for: indexPath) as! ValkyrieCreditCell
			cell.configure(with: upstreamEntries[indexPath.row])
			return cell

		case 3:
			let cell = UITableViewCell(style: .default, reuseIdentifier: "AckCell")
			cell.textLabel?.text = licenseFiles[indexPath.row].displayName
			cell.accessoryType = .disclosureIndicator
			return cell

		default:
			return UITableViewCell()
		}
	}

	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		defer { tableView.deselectRow(at: indexPath, animated: true) }

		switch indexPath.section {
		case 1:
			if let url = creditsEntries[indexPath.row].githubURL {
				UIApplication.shared.open(url, options: [:], completionHandler: nil)
			}
		case 2:
			if let url = upstreamEntries[indexPath.row].githubURL {
				UIApplication.shared.open(url, options: [:], completionHandler: nil)
			}
		case 3:
			let item = licenseFiles[indexPath.row]
			if let fileContents = loadFileContents(fileName: item.fileName) {
				let textViewController = LicenseViewController()
				textViewController.textContent = fileContents
				textViewController.titleText = item.displayName
				navigationController?.pushViewController(textViewController, animated: true)
			}
		default:
			break
		}
	}

	private func loadFileContents(fileName: String) -> String? {
		let fullPath = (Bundle.main.bundlePath as NSString).appendingPathComponent(fileName)
		return try? String(contentsOfFile: fullPath, encoding: .utf8)
	}
}
