//
//  Copyright (c) SRG SSR. All rights reserved.
//
//  License information is available from the LICENSE file.
//

import AVFoundation
import os

private var kResourceLoaderDelegate: Void?

private let kResourceLoaderQueue = DispatchQueue(label: "ch.srgssr.player.resource-loader")

private let kContentKeySession = AVContentKeySession(keySystem: .fairPlayStreaming)
private let kContentKeySessionQueue = DispatchQueue(label: "ch.srgssr.player.content-key-session")

enum Resource {
    /// 请求头随媒体项保存，避免换源后继承上一项的来源或鉴权信息。
    case simple(url: URL, headers: [String: String] = [:])
    case custom(url: URL, delegate: AVAssetResourceLoaderDelegate)
    case encrypted(url: URL, delegate: AVContentKeySessionDelegate)

    private static let logger = Logger(category: "Resource")

    var error: Error? {
        switch self {
        case let .custom(_, delegate: delegate):
            guard let failedDelegate = delegate as? FailedResourceLoaderDelegate else { return nil }
            return failedDelegate.error
        default:
            return nil
        }
    }

    /// 创建当前媒体的 AVURLAsset；无请求头时保留上游默认选项。
    private func asset(for url: URL, headers: [String: String] = [:], with configuration: PlayerConfiguration) -> AVURLAsset {
        var options: [String: Any] = [
            AVURLAssetAllowsConstrainedNetworkAccessKey: configuration.allowsConstrainedNetworkAccess
        ]
        // 沿用 BetterPlayer 的兼容方式；此键不是 Apple 受支持的 API，需要随系统升级验证。
        if !headers.isEmpty { options["AVURLAssetHTTPHeaderFieldsKey"] = headers }
        return AVURLAsset(url: url, options: options)
    }

    func urlAsset(with configuration: PlayerConfiguration) -> AVURLAsset {
        switch self {
        case let .simple(url: url, headers: headers):
            return asset(for: url, headers: headers, with: configuration)
        case let .custom(url: url, delegate: delegate):
            let asset = asset(for: url, with: configuration)
            asset.resourceLoader.setDelegate(delegate, queue: kResourceLoaderQueue)
            objc_setAssociatedObject(asset, &kResourceLoaderDelegate, delegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            return asset
        case let .encrypted(url: url, delegate: delegate):
#if targetEnvironment(simulator)
            Self.logger.error("FairPlay-encrypted assets cannot be played in the simulator")
            return asset(for: url, with: configuration)
#else
            let asset = asset(for: url, with: configuration)
            kContentKeySession.setDelegate(delegate, queue: kContentKeySessionQueue)
            kContentKeySession.addContentKeyRecipient(asset)
            return asset
#endif
        }
    }

    func playerItem(with configuration: PlayerConfiguration) -> AVPlayerItem {
        .init(asset: urlAsset(with: configuration), automaticallyLoadedAssetKeys: ["duration"])
    }
}

extension Resource: PlaybackResource {
    func contains(url: URL) -> Bool {
        switch self {
        case let .custom(url: customUrl, _) where customUrl == url:
            true
        default:
            false
        }
    }
}

extension Resource {
    static func loading() -> Self {
        .custom(url: .loading, delegate: LoadingResourceLoaderDelegate())
    }

    static func failing(error: Error) -> Self {
        .custom(url: .failing, delegate: FailedResourceLoaderDelegate(error: error))
    }
}

extension Resource: Equatable {
    static func == (lhs: Resource, rhs: Resource) -> Bool {
        switch (lhs, rhs) {
        case let (.simple(url: lhsUrl, headers: lhsHeaders), .simple(url: rhsUrl, headers: rhsHeaders)):
            // 同地址使用不同请求头时也必须重新建立媒体资源。
            return lhsUrl == rhsUrl && lhsHeaders == rhsHeaders
        case let (.custom(url: lhsUrl, delegate: lhsDelegate), .custom(url: rhsUrl, delegate: rhsDelegate)):
            return lhsUrl == rhsUrl && lhsDelegate === rhsDelegate
        case let (.encrypted(url: lhsUrl, delegate: lhsDelegate), .encrypted(url: rhsUrl, delegate: rhsDelegate)):
            return lhsUrl == rhsUrl && lhsDelegate === rhsDelegate
        default:
            return false
        }
    }
}
