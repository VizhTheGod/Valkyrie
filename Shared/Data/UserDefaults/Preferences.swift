//
//  Preferences.swift
//  FeatherTS
//

import Foundation
import UIKit

enum Preferences {
	@Storage(key: "Feather.DefaultRepos", defaultValue: false)
	static var defaultRepos: Bool

	@Storage(key: "Feather.AppUpdates", defaultValue: false)
	static var appUpdates: Bool

	@Storage(key: "Feather.BDefaultRepos", defaultValue: false)
	static var bDefaultRepos: Bool

	@Storage(key: "Feather.userIntefacerStyle", defaultValue: UIUserInterfaceStyle.unspecified.rawValue)
	static var preferredInterfaceStyle: Int

	@CodableStorage(key: "Feather.AppTintColor", defaultValue: CodableColor(UIColor(hex: "848ef9")))
	static var appTintColor: CodableColor

	@Storage(key: "Feather.OnboardingActive", defaultValue: true)
	static var isOnboardingActive: Bool

	@Storage(key: "Feather.AppDescriptionAppearence", defaultValue: 0)
	static var appDescriptionAppearence: Int

	@Storage(key: "UserPreferredLanguageCode", defaultValue: nil, callback: preferredLangChangedCallback)
	static var preferredLanguageCode: String?

	@Storage(key: "Feather.Beta", defaultValue: false)
	static var beta: Bool

	@CodableStorage(key: "SortOption", defaultValue: SortOption.default)
	static var currentSortOption: SortOption

	@Storage(key: "SortOptionAscending", defaultValue: true)
	static var currentSortOptionAscending: Bool

	// TrollStore installation method: 1 = custom (default), 0 = installd
	@Storage(key: "FeatherTS.InstallMethod", defaultValue: 1)
	static var trollStoreInstallMethod: Int

	// Default export archive extension: "ipa" or "tipa"
	@Storage(key: "FeatherTS.DefaultExportFormat", defaultValue: "tipa")
	static var defaultExportFormat: String
}

// MARK: - Callbacks
fileprivate extension Preferences {
	static func preferredLangChangedCallback(newValue: String?) {
		Bundle.preferredLocalizationBundle = .makeLocalizationBundle(preferredLanguageCode: newValue)
	}
}

// MARK: - Color
struct CodableColor: Codable {
	let red: CGFloat
	let green: CGFloat
	let blue: CGFloat
	let alpha: CGFloat

	var uiColor: UIColor {
		return UIColor(red: self.red, green: self.green, blue: self.blue, alpha: self.alpha)
	}

	init(_ color: UIColor) {
		var _red: CGFloat = 0, _green: CGFloat = 0, _blue: CGFloat = 0, _alpha: CGFloat = 0
		color.getRed(&_red, green: &_green, blue: &_blue, alpha: &_alpha)
		self.red = _red
		self.blue = _blue
		self.green = _green
		self.alpha = _alpha
	}
}
