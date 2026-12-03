//
//  SettingsCreditsTableCell.swift
//  Valkyrie
//

import UIKit
import Nuke

struct ValkyrieCreditEntry {
	let displayName: String
	let githubUsername: String
	let role: String

	var githubURL: URL? {
		URL(string: "https://github.com/\(githubUsername)")
	}

	var avatarURL: URL? {
		URL(string: "https://github.com/\(githubUsername).png")
	}

	var subtitleText: String {
		"@\(githubUsername) · \(role)"
	}

	var fallbackInitial: String {
		let cleaned = displayName.trimmingCharacters(in: CharacterSet(charactersIn: "@ "))
		return String(cleaned.prefix(1)).uppercased()
	}
}

final class ValkyrieCreditCell: UITableViewCell {
	static let reuseId = "ValkyrieCreditCell"

	private var imageTask: ImageTask?

	private let avatarContainer: UIView = {
		let v = UIView()
		v.translatesAutoresizingMaskIntoConstraints = false
		v.layer.cornerRadius = 22
		v.clipsToBounds = true
		v.backgroundColor = UIColor.tintColor.withAlphaComponent(0.14)
		return v
	}()

	private let fallbackLabel: UILabel = {
		let l = UILabel()
		l.translatesAutoresizingMaskIntoConstraints = false
		l.font = .systemFont(ofSize: 17, weight: .bold)
		l.textColor = .tintColor
		l.textAlignment = .center
		return l
	}()

	private let avatarImageView: UIImageView = {
		let iv = UIImageView()
		iv.translatesAutoresizingMaskIntoConstraints = false
		iv.contentMode = .scaleAspectFill
		iv.clipsToBounds = true
		return iv
	}()

	private let nameLabel: UILabel = {
		let l = UILabel()
		l.translatesAutoresizingMaskIntoConstraints = false
		l.font = .systemFont(ofSize: 16, weight: .semibold)
		l.textColor = .label
		l.lineBreakMode = .byTruncatingTail
		return l
	}()

	private let subtitleLabel: UILabel = {
		let l = UILabel()
		l.translatesAutoresizingMaskIntoConstraints = false
		l.font = .systemFont(ofSize: 13, weight: .regular)
		l.textColor = .secondaryLabel
		l.lineBreakMode = .byTruncatingTail
		return l
	}()

	override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
		super.init(style: style, reuseIdentifier: reuseIdentifier)
		setupUI()
	}

	required init?(coder: NSCoder) {
		super.init(coder: coder)
		setupUI()
	}

	override func prepareForReuse() {
		super.prepareForReuse()
		imageTask?.cancel()
		imageTask = nil
		avatarImageView.image = nil
		avatarImageView.isHidden = true
		fallbackLabel.isHidden = false
	}

	private func setupUI() {
		selectionStyle = .default
		if let arrow = UIImage(systemName: "arrow.up.forward")?.withTintColor(.tertiaryLabel, renderingMode: .alwaysOriginal) {
			accessoryView = UIImageView(image: arrow)
		}

		avatarContainer.addSubview(fallbackLabel)
		avatarContainer.addSubview(avatarImageView)
		contentView.addSubview(avatarContainer)
		contentView.addSubview(nameLabel)
		contentView.addSubview(subtitleLabel)

		NSLayoutConstraint.activate([
			avatarContainer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
			avatarContainer.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
			avatarContainer.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 10),
			avatarContainer.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -10),
			avatarContainer.widthAnchor.constraint(equalToConstant: 44),
			avatarContainer.heightAnchor.constraint(equalToConstant: 44),

			fallbackLabel.centerXAnchor.constraint(equalTo: avatarContainer.centerXAnchor),
			fallbackLabel.centerYAnchor.constraint(equalTo: avatarContainer.centerYAnchor),

			avatarImageView.topAnchor.constraint(equalTo: avatarContainer.topAnchor),
			avatarImageView.bottomAnchor.constraint(equalTo: avatarContainer.bottomAnchor),
			avatarImageView.leadingAnchor.constraint(equalTo: avatarContainer.leadingAnchor),
			avatarImageView.trailingAnchor.constraint(equalTo: avatarContainer.trailingAnchor),

			nameLabel.leadingAnchor.constraint(equalTo: avatarContainer.trailingAnchor, constant: 12),
			nameLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
			nameLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),

			subtitleLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
			subtitleLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),
			subtitleLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2),
			subtitleLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),
		])
	}

	func configure(with entry: ValkyrieCreditEntry) {
		nameLabel.text = entry.displayName
		subtitleLabel.text = entry.subtitleText
		fallbackLabel.text = entry.fallbackInitial.isEmpty ? "V" : entry.fallbackInitial
		fallbackLabel.isHidden = false
		avatarImageView.image = nil
		avatarImageView.isHidden = true

		imageTask?.cancel()
		guard let url = entry.avatarURL else { return }

		let request = ImageRequest(url: url)
		imageTask = ImagePipeline.shared.loadImage(with: request) { [weak self] result in
			guard let self = self else { return }
			if case .success(let response) = result {
				DispatchQueue.main.async {
					self.avatarImageView.image = response.image
					self.avatarImageView.isHidden = false
					self.fallbackLabel.isHidden = true
				}
			}
		}
	}
}
