//
//  AppSigner.swift
//  FeatherTS
//
//  TrollStore All-in-One app modifier pipeline (no .p12/.mobileprovision signing).
//  Modifies Info.plist, PlugIns/*.appex bundle IDs, icons, tweaks/dylibs, and strips
//  TSPreAppliedExploitType so embedded trollstorehelper cleanly applies CoreTrust signing.
//

import Foundation
import UIKit
import AlertKit
import CoreData

func signInitialApp(
	bundle: BundleOptions,
	mainOptions: SigningMainDataWrapper,
	signingOptions: SigningDataWrapper,
	appPath: URL,
	completion: @escaping (Result<(URL, NSManagedObject), Error>) -> Void
) {
	UIApplication.shared.isIdleTimerDisabled = true
	DispatchQueue(label: "FeatherTS.AppPrepare", qos: .userInitiated).async {
		let fileManager = FileManager.default
		let tmpDir = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		let tmpDirApp = tmpDir.appendingPathComponent(appPath.lastPathComponent)
		var iconURL = ""

		do {
			Debug.shared.log(message: "============================================")
			Debug.shared.log(message: "Preparing app for TrollStore: \(appPath.lastPathComponent)")
			Debug.shared.log(message: "============================================")
			try fileManager.createDirectory(at: tmpDir, withIntermediateDirectories: true)
			try fileManager.copyItem(at: appPath, to: tmpDirApp)

			let infoPlistURL = tmpDirApp.appendingPathComponent("Info.plist")
			guard let info = NSDictionary(contentsOf: infoPlistURL)?.mutableCopy() as? NSMutableDictionary else {
				throw NSError(
					domain: "FeatherTSAppPrepareError",
					code: 172,
					userInfo: [NSLocalizedDescriptionKey: "App bundle is missing Info.plist."]
				)
			}

			let originalBundleId = (info["CFBundleIdentifier"] as? String) ?? bundle.bundleId ?? ""

			try updateInfoPlist(
				infoDict: info,
				main: mainOptions,
				options: signingOptions,
				icon: mainOptions.mainOptions.iconURL,
				app: tmpDirApp,
				originalBundleId: originalBundleId
			)

			if let iconsDict = info["CFBundleIcons"] as? [String: Any],
			   let primaryIconsDict = iconsDict["CFBundlePrimaryIcon"] as? [String: Any],
			   let iconFiles = primaryIconsDict["CFBundleIconFiles"] as? [String],
			   let iconFileName = iconFiles.first {
				iconURL = iconFileName
			}

			// Inject tweaks (.dylib / .deb / .framework via ElleKit)
			let handler = TweakHandler(urls: signingOptions.signingOptions.toInject, app: tmpDirApp)
			try handler.getInputFiles()

			// Remove user-selected dylibs
			if !mainOptions.mainOptions.removeInjectPaths.isEmpty {
				if let appexe = try? TweakHandler.findExecutable(at: tmpDirApp) {
					_ = uninstallDylibs(filePath: appexe.path, dylibPaths: mainOptions.mainOptions.removeInjectPaths)
				}
			}

			try updatePlugIns(options: signingOptions, app: tmpDirApp)
			try removeDumbAssPlaceHolderExtension(options: signingOptions, app: tmpDirApp)
			if signingOptions.signingOptions.removeProvisioningFile {
				try updateMobileProvision(app: tmpDirApp)
			}

			// Strip TSPreAppliedExploitType recursively so trollstorehelper always re-signs modified apps
			stripPreAppliedExploitMarker(in: tmpDirApp)

			// Apply TrollStore Entitlements overrides if user enabled any
			if mainOptions.mainOptions.hasCustomTrollStoreEntitlements {
				try applyTrollStoreEntitlements(main: mainOptions, app: tmpDirApp)
			}

			let signedUUID = UUID().uuidString
			let signedRoot = getDocumentsDirectory().appendingPathComponent("Apps/Signed")
			try fileManager.createDirectory(at: signedRoot, withIntermediateDirectories: true)
			let signedPath = signedRoot.appendingPathComponent(signedUUID)
			try fileManager.moveItem(at: tmpDir, to: signedPath)

			let finalVersion = mainOptions.mainOptions.version ?? bundle.version ?? (info["CFBundleShortVersionString"] as? String) ?? "1.0"
			let finalName = mainOptions.mainOptions.name ?? bundle.name ?? (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? "App"
			let finalBundleId = mainOptions.mainOptions.bundleId ?? bundle.bundleId ?? originalBundleId

			DispatchQueue.main.async {
				var signedAppObject: NSManagedObject? = nil
				var coreDataError: Error? = nil

				CoreDataManager.shared.addToSignedApps(
					version: finalVersion,
					name: finalName,
					bundleidentifier: finalBundleId,
					iconURL: iconURL,
					uuid: signedUUID,
					appPath: appPath.lastPathComponent,
					timeToLive: Date.distantFuture,
					teamName: "TrollStore",
					originalSourceURL: bundle.sourceURL
				) { result in
					switch result {
					case .success(let signedApp):
						signedAppObject = signedApp
					case .failure(let error):
						coreDataError = error
						Debug.shared.log(message: "signInitialApp: \(error)", type: .error)
					}
				}

				UIApplication.shared.isIdleTimerDisabled = false

				if let error = coreDataError {
					completion(.failure(error))
					return
				}
				guard let appObj = signedAppObject else {
					completion(.failure(NSError(
						domain: "FeatherTSAppPrepareError",
						code: -1,
						userInfo: [NSLocalizedDescriptionKey: "Failed to save prepared app to CoreData."]
					)))
					return
				}

				Debug.shared.log(message: String.localized("SUCCESS_SIGNED", arguments: finalName), type: .success)
				Debug.shared.log(message: "============================================")
				completion(.success((signedPath, appObj)))
			}
		} catch {
			try? fileManager.removeItem(at: tmpDir)
			DispatchQueue.main.async {
				UIApplication.shared.isIdleTimerDisabled = false
				Debug.shared.log(message: "signInitialApp: \(error)", type: .critical)
				completion(.failure(error))
			}
		}
	}
}

func injectDylib(filePath: String, dylibPath: String, weakInject: Bool) -> Bool {
	let bCreate: Bool = false
	return InjectDyLib(filePath, dylibPath, weakInject, bCreate)
}

func changeDylib(filePath: String, oldPath: String, newPath: String) -> Bool {
	return ChangeDylibPath(filePath, oldPath, newPath)
}

func updateMobileProvision(app: URL) throws {
	let provisioningFilePath = app.appendingPathComponent("embedded.mobileprovision")
	if FileManager.default.fileExists(atPath: provisioningFilePath.path) {
		try FileManager.default.removeItem(at: provisioningFilePath)
		Debug.shared.log(message: "Removed embedded.mobileprovision")
	}
}

func listDylibs(filePath: String) -> [String]? {
	let dylibPathsArray = NSMutableArray()
	let success = ListDylibs(filePath, dylibPathsArray)
	if success, let dylibPaths = dylibPathsArray as? [String] {
		return dylibPaths
	} else {
		Debug.shared.log(message: "Failed to list dylibs.")
		return nil
	}
}

func uninstallDylibs(filePath: String, dylibPaths: [String]) -> Bool {
	return UninstallDylibs(filePath, dylibPaths)
}

func updatePlugIns(options: SigningDataWrapper, app: URL) throws {
	if options.signingOptions.removePlugins {
		let filemanager = FileManager.default
		let path = app.appendingPathComponent("PlugIns")
		if filemanager.fileExists(atPath: path.path) {
			try filemanager.removeItem(at: path)
			Debug.shared.log(message: "Removed PlugIns!")
		}
	}
}

func removeDumbAssPlaceHolderExtension(options: SigningDataWrapper, app: URL) throws {
	if options.signingOptions.removeWatchPlaceHolder {
		let filemanager = FileManager.default
		let path = app.appendingPathComponent("com.apple.WatchPlaceholder")
		if filemanager.fileExists(atPath: path.path) {
			try filemanager.removeItem(at: path)
			Debug.shared.log(message: "Removed placeholder watch app!")
		}
	}
}

func updateInfoPlist(
	infoDict: NSMutableDictionary,
	main: SigningMainDataWrapper,
	options: SigningDataWrapper,
	icon: UIImage?,
	app: URL,
	originalBundleId: String = ""
) throws {
	// 1. Update Custom Icon
	if let customIcon = main.mainOptions.iconURL {
		let imageSizes = [
			(width: 120, height: 120, name: "FRIcon60x60@2x.png"),
			(width: 152, height: 152, name: "FRIcon76x76@2x~ipad.png")
		]

		for imageSize in imageSizes {
			let resizedImage = customIcon.resize(imageSize.width, imageSize.height)
			let imageData = resizedImage.pngData()
			let fileURL = app.appendingPathComponent(imageSize.name)
			try imageData?.write(to: fileURL)
			Debug.shared.log(message: "Saved custom icon: \(imageSize.name)")
		}

		let cfBundleIcons: [String: Any] = [
			"CFBundlePrimaryIcon": [
				"CFBundleIconFiles": ["FRIcon60x60"],
				"CFBundleIconName": "FRIcon"
			]
		]

		let cfBundleIconsIpad: [String: Any] = [
			"CFBundlePrimaryIcon": [
				"CFBundleIconFiles": ["FRIcon60x60", "FRIcon76x76"],
				"CFBundleIconName": "FRIcon"
			]
		]

		infoDict["CFBundleIcons"] = cfBundleIcons
		infoDict["CFBundleIcons~ipad"] = cfBundleIconsIpad
	}

	// 2. Update Bundle Identifier (+ recursively sync PlugIns/*.appex, Extensions, Watch apps)
	if let newBundleId = main.mainOptions.bundleId?.trimmingCharacters(in: .whitespacesAndNewlines),
	   !newBundleId.isEmpty {
		let oldId = originalBundleId.isEmpty ? ((infoDict["CFBundleIdentifier"] as? String) ?? "") : originalBundleId
		infoDict["CFBundleIdentifier"] = newBundleId
		if !oldId.isEmpty && oldId != newBundleId {
			updateNestedBundleIdentifiers(in: app, oldBundleId: oldId, newBundleId: newBundleId)
		}
	}

	// 3. Update Display Name / Bundle Name (+ .lproj/InfoPlist.strings)
	if let newName = main.mainOptions.name?.trimmingCharacters(in: .whitespacesAndNewlines),
	   !newName.isEmpty {
		let oldDisplayName = infoDict["CFBundleDisplayName"] as? String
		let oldBundleName = infoDict["CFBundleName"] as? String
		infoDict["CFBundleDisplayName"] = newName
		infoDict["CFBundleName"] = newName
		if options.signingOptions.forceTryToLocalize || oldDisplayName != newName || oldBundleName != newName {
			updateLocalizedInfoPlist(in: app, newDisplayName: newName)
		}
	}

	// 4. Update Version (CFBundleShortVersionString + CFBundleVersion)
	if let newVersion = main.mainOptions.version?.trimmingCharacters(in: .whitespacesAndNewlines),
	   !newVersion.isEmpty {
		infoDict["CFBundleShortVersionString"] = newVersion
		infoDict["CFBundleVersion"] = newVersion
	}

	// 5. Remove TSPreAppliedExploitType so TrollStore always re-signs modified bundle
	infoDict.removeObject(forKey: "TSPreAppliedExploitType")

	// 6. Apply Info.plist Feature Toggles
	if options.signingOptions.forceFileSharing { infoDict.setObject(true, forKey: "UISupportsDocumentBrowser" as NSCopying) }
	if options.signingOptions.forceiTunesFileSharing { infoDict.setObject(true, forKey: "UIFileSharingEnabled" as NSCopying) }
	if options.signingOptions.removeSupportedDevices { infoDict.removeObject(forKey: "UISupportedDevices") }
	if options.signingOptions.removeURLScheme { infoDict.removeObject(forKey: "CFBundleURLTypes") }
	if options.signingOptions.forceProMotion { infoDict.setObject(true, forKey: "CADisableMinimumFrameDurationOnPhone" as NSCopying) }
	if options.signingOptions.forceGameMode { infoDict.setObject(true, forKey: "GCSupportsGameMode" as NSCopying) }
	if options.signingOptions.forceForceFullScreen { infoDict.setObject(true, forKey: "UIRequiresFullScreen" as NSCopying) }
	if options.signingOptions.forceMinimumVersion != "Automatic" { infoDict.setObject(options.signingOptions.forceMinimumVersion, forKey: "MinimumOSVersion" as NSCopying) }
	if options.signingOptions.forceLightDarkAppearence != "Automatic" { infoDict.setObject(options.signingOptions.forceLightDarkAppearence, forKey: "UIUserInterfaceStyle" as NSCopying) }

	try infoDict.write(to: app.appendingPathComponent("Info.plist"))
}

/// Recursively updates CFBundleIdentifier, WKCompanionAppBundleIdentifier, and NSExtension
/// bundle identifiers inside PlugIns/*.appex, Extensions/*.appex, and Watch/*.app.
func updateNestedBundleIdentifiers(in bundleDir: URL, oldBundleId: String, newBundleId: String) {
	let fm = FileManager.default
	let nestedContainers = ["PlugIns", "Extensions", "Watch"]

	for containerName in nestedContainers {
		let containerURL = bundleDir.appendingPathComponent(containerName)
		guard let items = try? fm.contentsOfDirectory(at: containerURL, includingPropertiesForKeys: nil) else {
			continue
		}

		for itemURL in items {
			let ext = itemURL.pathExtension.lowercased()
			guard ext == "appex" || ext == "app" else { continue }

			let subInfoURL = itemURL.appendingPathComponent("Info.plist")
			guard let subInfo = NSDictionary(contentsOf: subInfoURL)?.mutableCopy() as? NSMutableDictionary else {
				continue
			}

			if let subId = subInfo["CFBundleIdentifier"] as? String {
				if subId.hasPrefix(oldBundleId + ".") {
					let suffix = String(subId.dropFirst(oldBundleId.count))
					subInfo["CFBundleIdentifier"] = newBundleId + suffix
				} else if subId == oldBundleId {
					subInfo["CFBundleIdentifier"] = newBundleId
				} else {
					let safeComponent = itemURL.deletingPathExtension().lastPathComponent
						.replacingOccurrences(of: " ", with: "")
					subInfo["CFBundleIdentifier"] = "\(newBundleId).\(safeComponent)"
				}
			}

			if let companionId = subInfo["WKCompanionAppBundleIdentifier"] as? String {
				if companionId == oldBundleId || companionId.hasPrefix(oldBundleId + ".") {
					subInfo["WKCompanionAppBundleIdentifier"] = companionId.replacingOccurrences(of: oldBundleId, with: newBundleId)
				} else {
					subInfo["WKCompanionAppBundleIdentifier"] = newBundleId
				}
			}

			if let nsExt = subInfo["NSExtension"] as? [String: Any] {
				subInfo["NSExtension"] = replaceBundleIdPrefix(in: nsExt, oldBundleId: oldBundleId, newBundleId: newBundleId)
			}

			subInfo.removeObject(forKey: "TSPreAppliedExploitType")
			try? subInfo.write(to: subInfoURL)
			Debug.shared.log(message: "Synced nested bundle ID for \(itemURL.lastPathComponent)")

			// Recurse into nested Watch app PlugIns, etc.
			updateNestedBundleIdentifiers(in: itemURL, oldBundleId: oldBundleId, newBundleId: newBundleId)
		}
	}
}

private func replaceBundleIdPrefix(in value: Any, oldBundleId: String, newBundleId: String) -> Any {
	if let str = value as? String {
		if str == oldBundleId {
			return newBundleId
		}
		if str.hasPrefix(oldBundleId + ".") {
			return newBundleId + String(str.dropFirst(oldBundleId.count))
		}
		return str
	}
	if let dict = value as? [String: Any] {
		var out: [String: Any] = [:]
		for (k, v) in dict {
			out[k] = replaceBundleIdPrefix(in: v, oldBundleId: oldBundleId, newBundleId: newBundleId)
		}
		return out
	}
	if let arr = value as? [Any] {
		return arr.map { replaceBundleIdPrefix(in: $0, oldBundleId: oldBundleId, newBundleId: newBundleId) }
	}
	return value
}

func stripPreAppliedExploitMarker(in appDirectory: URL) {
	let fm = FileManager.default
	guard let enumerator = fm.enumerator(at: appDirectory, includingPropertiesForKeys: nil) else { return }
	for case let fileURL as URL in enumerator {
		if fileURL.lastPathComponent == "Info.plist",
		   let dict = NSDictionary(contentsOf: fileURL)?.mutableCopy() as? NSMutableDictionary,
		   dict["TSPreAppliedExploitType"] != nil {
			dict.removeObject(forKey: "TSPreAppliedExploitType")
			try? dict.write(to: fileURL)
			Debug.shared.log(message: "Removed TSPreAppliedExploitType from \(fileURL.path)")
		}
	}
}

func updateLocalizedInfoPlist(in appDirectory: URL, newDisplayName: String) {
	let fileManager = FileManager.default
	do {
		let contents = try fileManager.contentsOfDirectory(at: appDirectory, includingPropertiesForKeys: nil)
		let localizationBundles = contents.filter { $0.pathExtension == "lproj" }

		guard !localizationBundles.isEmpty else {
			return
		}

		for localizationBundle in localizationBundles {
			let infoPlistStringsURL = localizationBundle.appendingPathComponent("InfoPlist.strings")
			guard fileManager.fileExists(atPath: infoPlistStringsURL.path) else { continue }

			if let dict = NSDictionary(contentsOf: infoPlistStringsURL)?.mutableCopy() as? NSMutableDictionary {
				var modified = false
				if dict["CFBundleDisplayName"] != nil {
					dict["CFBundleDisplayName"] = newDisplayName
					modified = true
				}
				if dict["CFBundleName"] != nil {
					dict["CFBundleName"] = newDisplayName
					modified = true
				}
				if modified {
					try dict.write(to: infoPlistStringsURL)
					Debug.shared.log(message: "Updated localized InfoPlist.strings in \(localizationBundle.lastPathComponent)")
				}
			}
		}
	} catch {
		Debug.shared.log(message: "Unable to update localized InfoPlist.strings: \(error)", type: .debug)
	}
}

/// Dumps original entitlements from the main executable using bundled ldid, merges user-chosen
/// TrollStore entitlement overrides (JIT, no-sandbox, custom .plist), and ad-hoc pre-signs
/// the main executable so trollstorehelper preserves them during CoreTrust signing.
func applyTrollStoreEntitlements(main: SigningMainDataWrapper, app: URL) throws {
	let opts = main.mainOptions
	guard opts.hasCustomTrollStoreEntitlements else { return }

	guard let mainExecutable = try TweakHandler.findExecutable(at: app) else {
		throw NSError(
			domain: "ValkyrieEntitlementsError",
			code: 174,
			userInfo: [NSLocalizedDescriptionKey: "Could not locate app main executable to apply TrollStore entitlements."]
		)
	}

	let bridge = TrollStoreBridge.shared()
	guard bridge.isLdidInstalled() else {
		throw NSError(
			domain: "ValkyrieEntitlementsError",
			code: 173,
			userInfo: [NSLocalizedDescriptionKey: "Bundled ldid is missing; cannot merge TrollStore entitlements."]
		)
	}

	var merged: [String: Any] = [:]
	if let existing = bridge.dumpEntitlementsFromBinary(atPath: mainExecutable.path) {
		for (k, v) in existing {
			merged[k] = v
		}
	}

	// Merge custom XML plist first so explicit toggles take precedence if overlapping
	let customRaw = opts.customEntitlementsPlist.trimmingCharacters(in: .whitespacesAndNewlines)
	if !customRaw.isEmpty {
		guard let data = customRaw.data(using: .utf8),
			  let parsed = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
			throw NSError(
				domain: "ValkyrieEntitlementsError",
				code: 176,
				userInfo: [NSLocalizedDescriptionKey: "Custom entitlements plist is not valid XML property list dictionary."]
			)
		}
		for (k, v) in parsed {
			merged[k] = v
		}
	}

	if opts.enableJITEntitlement {
		merged["get-task-allow"] = true
	}
	if opts.disableSandboxEntitlement {
		merged["com.apple.private.security.no-sandbox"] = true
	}

	let plistData = try PropertyListSerialization.data(fromPropertyList: merged, format: .xml, options: 0)
	let tmpPlist = FileManager.default.temporaryDirectory.appendingPathComponent("valkyrie-ent-\(UUID().uuidString).plist")
	defer { try? FileManager.default.removeItem(at: tmpPlist) }
	try plistData.write(to: tmpPlist, options: .atomic)

	let res = bridge.presignBinary(atPath: mainExecutable.path, withEntitlementsPlistPath: tmpPlist.path)
	if res.exitCode != 0 {
		throw NSError(
			domain: "ValkyrieEntitlementsError",
			code: Int(res.exitCode),
			userInfo: [NSLocalizedDescriptionKey: "Failed to pre-sign binary with custom entitlements: \(res.errorMessage)"]
		)
	}

	Debug.shared.log(message: "Applied merged TrollStore entitlements (\(merged.count) keys) to \(mainExecutable.lastPathComponent)", type: .success)
}
