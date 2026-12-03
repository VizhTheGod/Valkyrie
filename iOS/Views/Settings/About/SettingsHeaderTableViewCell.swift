//
//  SettingsHeaderTableViewCell.swift
//  Valkyrie
//

import UIKit

class HeaderTableViewCell: UITableViewCell {
	private let iconView: UIImageView = {
		let iv = UIImageView()
		iv.translatesAutoresizingMaskIntoConstraints = false
		iv.contentMode = .scaleAspectFill
		iv.layer.cornerRadius = 18
		iv.layer.cornerCurve = .continuous
		iv.clipsToBounds = true
		return iv
	}()

	let titleLabel: UILabel = {
		let l = UILabel()
		l.translatesAutoresizingMaskIntoConstraints = false
		l.font = UIFont.systemFont(ofSize: 24, weight: .bold)
		l.textColor = .label
		l.textAlignment = .center
		return l
	}()

	let versionLabel: UILabel = {
		let l = UILabel()
		l.translatesAutoresizingMaskIntoConstraints = false
		l.font = UIFont.systemFont(ofSize: 13.5, weight: .medium)
		l.textColor = .secondaryLabel
		l.textAlignment = .center
		return l
	}()

	override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
		super.init(style: style, reuseIdentifier: reuseIdentifier)
		setupViews()
	}

	required init?(coder: NSCoder) {
		super.init(coder: coder)
		setupViews()
	}

	private func setupViews() {
		backgroundColor = .clear
		contentView.backgroundColor = .clear
		selectionStyle = .none

		contentView.addSubview(iconView)
		contentView.addSubview(titleLabel)
		contentView.addSubview(versionLabel)

		NSLayoutConstraint.activate([
			iconView.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
			iconView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 18),
			iconView.widthAnchor.constraint(equalToConstant: 72),
			iconView.heightAnchor.constraint(equalToConstant: 72),

			titleLabel.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
			titleLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 12),
			titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 16),
			titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -16),

			versionLabel.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
			versionLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3),
			versionLabel.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 16),
			versionLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -16),
			versionLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12)
		])
	}

	func configure(withTitle title: String, versionString: String) {
		titleLabel.text = title
		versionLabel.text = versionString
		if let icon = currentAppIcon() {
			iconView.image = icon
		} else {
			iconView.image = UIImage(systemName: "app.fill")
			iconView.tintColor = .tintColor
		}
	}

	private func currentAppIcon() -> UIImage? {
		if let altName = UIApplication.shared.alternateIconName, let img = UIImage(named: altName) {
			return img
		}
		return UIImage(named: "AppIcon60x60")
	}
}
