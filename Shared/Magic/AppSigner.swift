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

			// Sync Entitlements when Bundle ID changed (main app + PlugIns/Extensions/Watch)
			// and merge user TrollStore Entitlements overrides in a single ldid pre-sign pass.
			let resolvedNewBundleId = mainOptions.mainOptions.bundleId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
			let bundleIdChanged = !originalBundleId.isEmpty && !resolvedNewBundleId.isEmpty && originalBundleId != resolvedNewBundleId
			if bundleIdChanged || mainOptions.mainOptions.hasCustomTrollStoreEntitlements {
				try syncAndApplyEntitlements(
					main: mainOptions,
					app: tmpDirApp,
					oldBundleId: originalBundleId,
					newBundleId: bundleIdChanged ? resolvedNewBundleId : originalBundleId
				)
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

	// 2. Update Bundle Identifier (+ recursively sync PlugIns/*.appex, Extensions, Watch apps & App Group strings)
	if let newBundleId = main.mainOptions.bundleId?.trimmingCharacters(in: .whitespacesAndNewlines),
	   !newBundleId.isEmpty {
		let oldId = originalBundleId.isEmpty ? ((infoDict["CFBundleIdentifier"] as? String) ?? "") : originalBundleId
		infoDict["CFBundleIdentifier"] = newBundleId
		if !oldId.isEmpty && oldId != newBundleId {
			replaceAppGroupReferences(in: infoDict, oldBundleId: oldId, newBundleId: newBundleId)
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

			replaceAppGroupReferences(in: subInfo, oldBundleId: oldBundleId, newBundleId: newBundleId)

			subInfo.removeObject(forKey: "TSPreAppliedExploitType")
			try? subInfo.write(to: subInfoURL)
			Debug.shared.log(message: "Synced nested bundle ID for \(itemURL.lastPathComponent)")

			// Recurse into nested Watch app PlugIns, etc.
			updateNestedBundleIdentifiers(in: itemURL, oldBundleId: oldBundleId, newBundleId: newBundleId)
		}
	}
}

private func replaceAppGroupReferences(in dict: NSMutableDictionary, oldBundleId: String, newBundleId: String) {
	let oldGroup = "group.\(oldBundleId)"
	let newGroup = "group.\(newBundleId)"
	guard let keys = dict.allKeys as? [String] else { return }
	for key in keys {
		guard let val = dict[key] else { continue }
		let updated = replaceGroupToken(in: val, oldGroup: oldGroup, newGroup: newGroup)
		dict[key] = updated
	}
}

private func replaceGroupToken(in value: Any, oldGroup: String, newGroup: String) -> Any {
	if let str = value as? String {
		if str.contains(oldGroup) {
			return replaceBoundedToken(in: str, oldToken: oldGroup, newToken: newGroup)
		}
		return str
	}
	if let dict = value as? [String: Any] {
		var out: [String: Any] = [:]
		for (k, v) in dict {
			out[k] = replaceGroupToken(in: v, oldGroup: oldGroup, newGroup: newGroup)
		}
		return out
	}
	if let arr = value as? [Any] {
		return arr.map { replaceGroupToken(in: $0, oldGroup: oldGroup, newGroup: newGroup) }
	}
	return value
}

/// Replaces `oldToken` with `newToken` only at identifier boundaries (start/`.`) and (end/`.`/`*`).
private func replaceBoundedToken(in source: String, oldToken: String, newToken: String) -> String {
	guard !oldToken.isEmpty, source.contains(oldToken) else { return source }
	var result = ""
	var searchStart = source.startIndex

	while searchStart < source.endIndex,
		  let range = source.range(of: oldToken, range: searchStart..<source.endIndex) {
		let beforeOK: Bool = {
			if range.lowerBound == source.startIndex { return true }
			let prev = source[source.index(before: range.lowerBound)]
			return prev == "." || prev == ")" || prev == "/" || prev == ":"
		}()
		let afterOK: Bool = {
			if range.upperBound == source.endIndex { return true }
			let next = source[range.upperBound]
			return next == "." || next == "*" || next == "/" || next == ":"
		}()

		if beforeOK && afterOK {
			result += source[searchStart..<range.lowerBound]
			result += newToken
			searchStart = range.upperBound
		} else {
			result += source[searchStart..<range.upperBound]
			searchStart = range.upperBound
		}
	}
	if searchStart < source.endIndex {
		result += source[searchStart..<source.endIndex]
	}
	return result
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

/// Synchronizes App Groups, application-identifier, keychain-access-groups, and iCloud entitlements
/// across the main app AND all nested PlugIns/*.appex / Extensions/*.appex / Watch/*.app when Bundle ID
/// changes, and merges user TrollStore Entitlements overrides (JIT, no-sandbox, custom .plist) into a
/// single ldid pre-sign pass so trollstorehelper preserves them during CoreTrust signing.
func syncAndApplyEntitlements(
	main: SigningMainDataWrapper,
	app: URL,
	oldBundleId: String,
	newBundleId: String
) throws {
	let opts = main.mainOptions
	let bundleIdChanged = !oldBundleId.isEmpty && !newBundleId.isEmpty && oldBundleId != newBundleId
	guard bundleIdChanged || opts.hasCustomTrollStoreEntitlements else { return }

	let bridge = TrollStoreBridge.shared()
	guard bridge.isLdidInstalled() else {
		if opts.hasCustomTrollStoreEntitlements {
			throw NSError(
				domain: "ValkyrieEntitlementsError",
				code: 173,
				userInfo: [NSLocalizedDescriptionKey: "Bundled ldid is missing; cannot apply TrollStore entitlements."]
			)
		}
		Debug.shared.log(message: "Bundled ldid not found; skipping automatic entitlement sync.", type: .warning)
		return
	}

	// 1. Main executable (bundle ID entitlement sync + user TrollStore overrides merged in one pass)
	guard let mainExecutable = try TweakHandler.findExecutable(at: app) else {
		throw NSError(
			domain: "ValkyrieEntitlementsError",
			code: 174,
			userInfo: [NSLocalizedDescriptionKey: "Could not locate app main executable to apply entitlements."]
		)
	}

	let nestedBundles = bundleIdChanged ? collectNestedAppBundles(in: app) : []
	let hasNestedBundles = !nestedBundles.isEmpty

	try processBinaryEntitlements(
		executableURL: mainExecutable,
		isMainApp: true,
		oldMainBundleId: oldBundleId,
		newMainBundleId: newBundleId,
		targetBundleId: newBundleId,
		bundleIdChanged: bundleIdChanged,
		hasNestedBundles: hasNestedBundles,
		userOverrides: opts.hasCustomTrollStoreEntitlements ? opts : nil,
		bridge: bridge
	)

	// 2. Nested PlugIns/*.appex, Extensions/*.appex, Watch/*.app (recursive)
	if bundleIdChanged {
		for nestedURL in nestedBundles {
			let subInfoURL = nestedURL.appendingPathComponent("Info.plist")
			guard let subInfo = NSDictionary(contentsOf: subInfoURL),
				  let execName = subInfo["CFBundleExecutable"] as? String,
				  !execName.isEmpty else {
				continue
			}
			let execURL = nestedURL.appendingPathComponent(execName)
			guard FileManager.default.fileExists(atPath: execURL.path) else { continue }
			let subTargetBundleId = (subInfo["CFBundleIdentifier"] as? String) ?? newBundleId

			do {
				try processBinaryEntitlements(
					executableURL: execURL,
					isMainApp: false,
					oldMainBundleId: oldBundleId,
					newMainBundleId: newBundleId,
					targetBundleId: subTargetBundleId,
					bundleIdChanged: true,
					hasNestedBundles: false,
					userOverrides: nil,
					bridge: bridge
				)
			} catch {
				// Non-fatal for extensions (e.g., encrypted extension binaries)
				Debug.shared.log(message: "Warning: skipped entitlement sync for \(nestedURL.lastPathComponent): \(error.localizedDescription)", type: .warning)
			}
		}
	}
}

private func collectNestedAppBundles(in bundleDir: URL) -> [URL] {
	let fm = FileManager.default
	var result: [URL] = []
	for containerName in ["PlugIns", "Extensions", "Watch"] {
		let containerURL = bundleDir.appendingPathComponent(containerName)
		guard let items = try? fm.contentsOfDirectory(at: containerURL, includingPropertiesForKeys: nil) else {
			continue
		}
		for itemURL in items {
			let ext = itemURL.pathExtension.lowercased()
			guard ext == "appex" || ext == "app" else { continue }
			result.append(itemURL)
			result.append(contentsOf: collectNestedAppBundles(in: itemURL))
		}
	}
	return result
}

private func processBinaryEntitlements(
	executableURL: URL,
	isMainApp: Bool,
	oldMainBundleId: String,
	newMainBundleId: String,
	targetBundleId: String,
	bundleIdChanged: Bool,
	hasNestedBundles: Bool,
	userOverrides: MainSigningOptions?,
	bridge: TrollStoreBridge
) throws {
	let execName = executableURL.lastPathComponent
	let existing = bridge.dumpEntitlementsFromBinary(atPath: executableURL.path)
	Debug.shared.log(
		message: "[EntSync] \(execName) (main=\(isMainApp)): existing=\(existing != nil) (keys=\(existing?.count ?? 0)), bundleIdChanged=\(bundleIdChanged)",
		type: .info
	)

	// If binary has no original entitlements:
	// - For nested extensions without user overrides, skip.
	// - For main app when bundleIdChanged == true, synthesize base entitlements so App Group works cleanly.
	if existing == nil && userOverrides == nil && !(isMainApp && bundleIdChanged) {
		return
	}

	var merged: [String: Any] = [:]
	if let existing = existing {
		for (k, v) in existing {
			merged[k] = v
		}
	} else if isMainApp && bundleIdChanged {
		merged["application-identifier"] = "TROLLTROLL.\(newMainBundleId)"
		merged["com.apple.developer.team-identifier"] = "TROLLTROLL"
		merged["com.apple.security.application-groups"] = ["group.\(newMainBundleId)"]
		merged["keychain-access-groups"] = ["TROLLTROLL.*", "com.apple.token"]
		merged["com.apple.private.security.container-required"] = newMainBundleId
		Debug.shared.log(
			message: "[EntSync] \(execName): synthesized base entitlements with group.\(newMainBundleId)",
			type: .info
		)
	}

	var modified = (existing == nil && isMainApp && bundleIdChanged)

	if bundleIdChanged && existing != nil {
		// 0. com.apple.private.security.container-required (TrollStore previously-signed IPAs pin old bundle ID string here!)
		if let oldContainerReq = merged["com.apple.private.security.container-required"] as? String {
			if userOverrides?.disableSandboxEntitlement == true {
				merged.removeValue(forKey: "com.apple.private.security.container-required")
				Debug.shared.log(message: "[EntSync] \(execName) container-required: \(oldContainerReq) -> <removed for no-sandbox>", type: .info)
				modified = true
			} else if oldContainerReq != targetBundleId {
				merged["com.apple.private.security.container-required"] = targetBundleId
				Debug.shared.log(message: "[EntSync] \(execName) container-required: \(oldContainerReq) -> \(targetBundleId)", type: .info)
				modified = true
			}
		}

		// 1. com.apple.security.application-groups
		// Replace oldMainBundleId -> newMainBundleId AND always ensure "group.<newMainBundleId>" exists
		// (handles forks like NagramiX/Telegram where original group name may differ from CFBundleIdentifier)
		let requiredGroup = "group.\(newMainBundleId)"
		if let groups = merged["com.apple.security.application-groups"] as? [String] {
			var updated = groups.map { replaceBoundedToken(in: $0, oldToken: oldMainBundleId, newToken: newMainBundleId) }
			if !updated.contains(requiredGroup) {
				updated.append(requiredGroup)
			}
			if updated != groups {
				merged["com.apple.security.application-groups"] = updated
				Debug.shared.log(message: "[EntSync] \(execName) application-groups: \(groups) -> \(updated)", type: .info)
				modified = true
			}
		} else if isMainApp && hasNestedBundles {
			merged["com.apple.security.application-groups"] = [requiredGroup]
			Debug.shared.log(message: "[EntSync] \(execName) application-groups: <none> -> [\(requiredGroup)]", type: .info)
			modified = true
		}

		// 2. application-identifier (sync main app OR exact PlugIn CFBundleIdentifier, preserving TeamID prefix)
		if let appIdEnt = merged["application-identifier"] as? String {
			let updatedAppId = rewriteApplicationIdentifier(
				original: appIdEnt,
				oldMainBundleId: oldMainBundleId,
				newMainBundleId: newMainBundleId,
				targetBundleId: targetBundleId,
				isMainApp: isMainApp
			)
			if updatedAppId != appIdEnt {
				merged["application-identifier"] = updatedAppId
				Debug.shared.log(message: "[EntSync] \(execName) application-identifier: \(appIdEnt) -> \(updatedAppId)", type: .info)
				modified = true
			}
		}

		// 3. keychain-access-groups
		if let keychainGroups = merged["keychain-access-groups"] as? [String] {
			let updated = keychainGroups.map { replaceBoundedToken(in: $0, oldToken: oldMainBundleId, newToken: newMainBundleId) }
			if updated != keychainGroups {
				merged["keychain-access-groups"] = updated
				modified = true
			}
		}

		// 4. com.apple.developer.icloud-container-identifiers
		if let icloudContainers = merged["com.apple.developer.icloud-container-identifiers"] as? [String] {
			let updated = icloudContainers.map { replaceBoundedToken(in: $0, oldToken: oldMainBundleId, newToken: newMainBundleId) }
			if updated != icloudContainers {
				merged["com.apple.developer.icloud-container-identifiers"] = updated
				modified = true
			}
		}

		// 5. com.apple.developer.ubiquity-kvstore-identifier
		if let kvStore = merged["com.apple.developer.ubiquity-kvstore-identifier"] as? String {
			let updated = replaceBoundedToken(in: kvStore, oldToken: oldMainBundleId, newToken: newMainBundleId)
			if updated != kvStore {
				merged["com.apple.developer.ubiquity-kvstore-identifier"] = updated
				modified = true
			}
		}
	}

	// Merge user TrollStore Entitlements overrides (main app only)
	if let opts = userOverrides {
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
			modified = true
		}

		if opts.enableJITEntitlement {
			merged["get-task-allow"] = true
			modified = true
		}
		if opts.disableSandboxEntitlement {
			merged["com.apple.private.security.no-sandbox"] = true
			merged.removeValue(forKey: "com.apple.private.security.container-required")
			modified = true
		}
	}

	// Always force ad-hoc pre-sign on main app when Bundle ID changed so any old fake CoreTrust cert
	// is invalidated and trollstorehelper is guaranteed to re-sign cleanly (never fast-path).
	if isMainApp && bundleIdChanged {
		modified = true
	}

	guard modified else { return }

	let plistData = try PropertyListSerialization.data(fromPropertyList: merged, format: .xml, options: 0)
	let tmpPlist = FileManager.default.temporaryDirectory.appendingPathComponent("valkyrie-ent-\(UUID().uuidString).plist")
	defer { try? FileManager.default.removeItem(at: tmpPlist) }
	try plistData.write(to: tmpPlist, options: .atomic)

	let res = bridge.presignBinary(atPath: executableURL.path, withEntitlementsPlistPath: tmpPlist.path)
	Debug.shared.log(
		message: "[EntSync] presignBinary(\(execName)) exit=\(res.exitCode): \(res.errorMessage)",
		type: res.exitCode == 0 ? .success : .error
	)
	if res.exitCode != 0 {
		throw NSError(
			domain: "ValkyrieEntitlementsError",
			code: Int(res.exitCode),
			userInfo: [NSLocalizedDescriptionKey: "ldid pre-sign failed for \(execName): \(res.errorMessage)"]
		)
	}
}

private func rewriteApplicationIdentifier(
	original: String,
	oldMainBundleId: String,
	newMainBundleId: String,
	targetBundleId: String,
	isMainApp: Bool
) -> String {
	// First try direct bounded replacement of oldMainBundleId -> newMainBundleId (preserves TeamID prefix & extension suffix)
	let replaced = replaceBoundedToken(in: original, oldToken: oldMainBundleId, newToken: newMainBundleId)
	if replaced != original {
		return replaced
	}

	// For nested PlugIns whose CFBundleIdentifier was rewritten to `targetBundleId` (even if original didn't share main prefix),
	// preserve the leading TeamID prefix (e.g. "ABC1234567.") if present.
	if !isMainApp, !targetBundleId.isEmpty {
		if let dotIdx = original.firstIndex(of: ".") {
			let prefix = String(original[..<dotIdx])
			let suffix = String(original[original.index(after: dotIdx)...])
			if suffix != targetBundleId {
				return "\(prefix).\(targetBundleId)"
			}
		} else if original != targetBundleId {
			return targetBundleId
		}
	}

	return original
}
