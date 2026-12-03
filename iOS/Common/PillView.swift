//
//  PillView.swift
//  FeatherTS
//

import UIKit

class PillView: UIView {
	private let iconImageView: UIImageView = {
		let imageView = UIImageView()
		imageView.translatesAutoresizingMaskIntoConstraints = false
		return imageView
	}()

	private var label: UILabel = {
		let label = UILabel()
		label.font = UIFont.systemFont(ofSize: 12)
		label.textAlignment = .center
		label.translatesAutoresizingMaskIntoConstraints = false
		return label
	}()

	private let padding: UIEdgeInsets

	init(text: String, backgroundColor: UIColor, iconName: String? = nil, padding: UIEdgeInsets = .init(top: 6, left: 8, bottom: 6, right: 8)) {
		self.padding = padding
		super.init(frame: .zero)

		self.backgroundColor = backgroundColor.withAlphaComponent(0.1)
		layer.cornerRadius = 12
		layer.cornerCurve = .continuous
		clipsToBounds = true

		if let iconName = iconName {
			iconImageView.image = UIImage(systemName: iconName)
			iconImageView.tintColor = backgroundColor
			addSubview(iconImageView)
		}

		addSubview(label)
		label.text = text
		label.textColor = backgroundColor

		setupConstraints(iconName: iconName != nil)
	}

	private func setupConstraints(iconName: Bool) {
		var constraints: [NSLayoutConstraint] = [
			label.topAnchor.constraint(equalTo: topAnchor, constant: padding.top),
			label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding.bottom),
			label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding.right),
		]
		if iconName {
			constraints.append(contentsOf: [
				iconImageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding.left),
				iconImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
				iconImageView.widthAnchor.constraint(equalToConstant: 16),
				iconImageView.heightAnchor.constraint(equalToConstant: 16),
				label.leadingAnchor.constraint(equalTo: iconImageView.trailingAnchor, constant: 4),
			])
		} else {
			constraints.append(label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding.left))
		}
		NSLayoutConstraint.activate(constraints)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
}
