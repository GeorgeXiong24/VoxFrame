import Foundation
import UIKit
import Photos
import Vision
import Observation

/// A locally discovered memorable old photo from the elder's iPhone album (never screenshots or junk).
struct DiscoveredAlbumPhoto: Identifiable {
    let id: String // PHAsset.localIdentifier
    let asset: PHAsset
    let thumbnail: UIImage
    let yearBadgeText: String
    let subtitleText: String
    let isOnThisDay: Bool
}

/// Curated warm Chinese life-story topic prompts for photo-free reminiscence ("年代话匣子").
struct EraTopicPrompt: Identifiable, Equatable {
    let id: String
    let eraBadge: String
    let title: String
    let subtitle: String
    let openingQuestion: String

    static let curatedCatalog: [EraTopicPrompt] = [
        EraTopicPrompt(
            id: "first_job",
            eraBadge: "青春奋斗",
            title: "第一份工作的日子",
            subtitle: "刚参加工作领到第一笔工资时的喜悦",
            openingQuestion: "咱们聊聊您年轻时候第一份工作吧！当时是怎么进的单位，领到第一笔工资那天您先买了啥呀？"
        ),
        EraTopicPrompt(
            id: "signature_dish",
            eraBadge: "烟火家味",
            title: "家里最拿手的一道菜",
            subtitle: "逢年过节大伙儿抢着吃的招牌好菜",
            openingQuestion: "听说家家都有一道压箱底的拿手菜，您最拿手、家里人最爱吃的是哪一道呀？当初跟谁学的手艺？"
        ),
        EraTopicPrompt(
            id: "first_appliance",
            eraBadge: "岁月印记",
            title: "家里添置的第一件大电器",
            subtitle: "黑白电视、缝纫机、二八大杠自行车",
            openingQuestion: "回想当年家里攒钱买下第一件大物件——比如电视机、缝纫机或者自行车，扛回家那天街坊邻居都是啥热闹情形呀？"
        ),
        EraTopicPrompt(
            id: "spring_festival",
            eraBadge: "年味回忆",
            title: "记忆里最热闹的一个春节",
            subtitle: "备年货、贴春联、放鞭炮的团圆时光",
            openingQuestion: "在您记忆里，哪一年的春节过得最红火难忘？那天从早到晚家里都忙活了些什么好玩的事儿？"
        ),
        EraTopicPrompt(
            id: "farthest_trip",
            eraBadge: "远方风景",
            title: "年轻时最难忘的一次出门",
            subtitle: "第一次坐绿皮火车或去外地看风景",
            openingQuestion: "咱们聊聊您印象最深的一次出门远行吧！当年坐的啥车、和谁一起去的，路上遇到过哪件至今想起来还乐呵的小插曲？"
        ),
        EraTopicPrompt(
            id: "old_neighbors",
            eraBadge: "邻里温情",
            title: "老房子和大院里的好街坊",
            subtitle: "夏夜摇蒲扇乘凉、互相借酱油的日子",
            openingQuestion: "以前住老房子或者单位大院的时候，哪位老街坊让您印象最深？夏天晚上大伙儿聚在门口乘凉都聊些啥呀？"
        ),
        EraTopicPrompt(
            id: "meeting_spouse",
            eraBadge: "相濡以沫",
            title: "和老伴初次见面的情形",
            subtitle: "当年相识相知、一起过日子的起点",
            openingQuestion: "好想听您讲讲当年和老伴是怎么认识的呀！头一回见面是在啥地方，当时您对他的第一印象是怎样的？"
        ),
        EraTopicPrompt(
            id: "childhood_snack",
            eraBadge: "童年味道",
            title: "小时候最馋的一口零嘴",
            subtitle: "爆米花、糖葫芦、老冰棍与小卖部",
            openingQuestion: "小时候兜里揣着几分钱，您最馋校门口或者胡同里的哪一口零嘴呀？为了解馋干过什么好玩的事儿？"
        ),
        EraTopicPrompt(
            id: "best_friend",
            eraBadge: "一世情谊",
            title: "年轻时最铁的一位老朋友",
            subtitle: "一起上下学、一起闯荡的知心老友",
            openingQuestion: "您这辈子处得最铁的那位老朋友是谁呀？年轻时候你们俩一起干过哪件到现在提起来都忍不住笑的趣事？"
        ),
        EraTopicPrompt(
            id: "raising_kids",
            eraBadge: "天伦之乐",
            title: "孩子小时候最逗的一件事",
            subtitle: "成长路上的童言无忌与暖心瞬间",
            openingQuestion: "家里孩子小时候，哪件调皮捣蛋或者贴心懂事的小插曲，让您到现在一想起来心里就暖洋洋的？"
        )
    ]
}

/// 100% On-device smart PhotoKit discovery service that finds unchatted, non-screenshot old photos
/// (prioritizing "On This Day / Same Month in Past Years" & older portraits) so elders never have to hunt through 5,000 WeChat images.
@Observable
@MainActor
final class AlbumMemoryDiscoveryService {
    var authorizationStatus: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    var isScanning: Bool = false
    var discoveredPhotos: [DiscoveredAlbumPhoto] = []
    var currentPhotoIndex: Int = 0
    var currentTopicIndex: Int = 0

    private var hasScannedThisLaunch: Bool = false

    var currentDiscoveredPhoto: DiscoveredAlbumPhoto? {
        guard !discoveredPhotos.isEmpty else { return nil }
        return discoveredPhotos[currentPhotoIndex % discoveredPhotos.count]
    }

    var currentTopic: EraTopicPrompt {
        let catalog = EraTopicPrompt.curatedCatalog
        return catalog[currentTopicIndex % catalog.count]
    }

    func refreshIfAuthorized(excluding chattedIDs: [String]) {
        authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard authorizationStatus == .authorized || authorizationStatus == .limited else { return }
        guard !hasScannedThisLaunch || discoveredPhotos.isEmpty else { return }
        hasScannedThisLaunch = true
        scanAlbum(excluding: chattedIDs)
    }

    func requestAccessAndScan(excluding chattedIDs: [String]) {
        Task {
            let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            await MainActor.run {
                self.authorizationStatus = status
                if status == .authorized || status == .limited {
                    self.hasScannedThisLaunch = true
                    self.scanAlbum(excluding: chattedIDs)
                }
            }
        }
    }

    func showNextPhoto() {
        guard !discoveredPhotos.isEmpty else { return }
        currentPhotoIndex = (currentPhotoIndex + 1) % discoveredPhotos.count
    }

    func showNextTopic() {
        currentTopicIndex = (currentTopicIndex + 1) % EraTopicPrompt.curatedCatalog.count
    }

    /// Loads full-resolution image & metadata when the elder taps a discovered home photo card.
    func loadFullPendingItem(for item: DiscoveredAlbumPhoto) async -> PendingPhotoItem? {
        let asset = item.asset
        let imageData: Data? = await withCheckedContinuation { continuation in
            let opts = PHImageRequestOptions()
            opts.deliveryMode = .highQualityFormat
            opts.isNetworkAccessAllowed = true
            opts.isSynchronous = false
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: opts) { data, _, _, _ in
                continuation.resume(returning: data)
            }
        }

        guard let data = imageData, let uiImage = UIImage(data: data) else { return nil }
        var meta = await PhotoMetadataExtractor.extract(from: data, assetIdentifier: asset.localIdentifier)
        if meta.captureDateText == nil, let created = asset.creationDate {
            let f = DateFormatter()
            f.locale = Locale(identifier: "zh-CN")
            f.dateFormat = "yyyy年M月d日"
            meta.captureDateText = f.string(from: created)
        }
        let faces = await FaceTaggingService.detectFaces(in: uiImage)
        return PendingPhotoItem(image: uiImage, metadata: meta, faceTags: faces)
    }

    private func scanAlbum(excluding chattedIDs: [String]) {
        guard !isScanning else { return }
        isScanning = true
        let excludedSet = Set(chattedIDs)

        Task.detached(priority: .utility) {
            let fetchOptions = PHFetchOptions()
            fetchOptions.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
            fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
            let allAssets = PHAsset.fetchAssets(with: fetchOptions)

            let cal = Calendar.current
            let now = Date()
            let currentMonth = cal.component(.month, from: now)
            let currentYear = cal.component(.year, from: now)

            var sameMonthPast: [PHAsset] = []
            var olderTreasures: [PHAsset] = []
            var fallbackRecent: [PHAsset] = []

            let total = allAssets.count
            // Sample up to 900 assets evenly across the timeline for instant speed even on 20,000-photo libraries
            let strideStep = max(1, total / 900)
            var idx = 0
            while idx < total {
                let asset = allAssets.object(at: idx)
                idx += strideStep

                // Filter out screenshots, tiny WeChat memes, and already-chatted photos
                if asset.mediaSubtypes.contains(.photoScreenshot) { continue }
                if asset.pixelWidth < 600 || asset.pixelHeight < 600 { continue }
                if excludedSet.contains(asset.localIdentifier) { continue }

                if let created = asset.creationDate {
                    let y = cal.component(.year, from: created)
                    let m = cal.component(.month, from: created)
                    if y < currentYear && m == currentMonth {
                        sameMonthPast.append(asset)
                    } else if y < currentYear {
                        olderTreasures.append(asset)
                    } else {
                        fallbackRecent.append(asset)
                    }
                } else {
                    fallbackRecent.append(asset)
                }
            }

            // Pick a diverse candidate pool prioritizing "On This Month in Past Years" & older photos
            let pool: [PHAsset] = Array(
                (sameMonthPast.shuffled().prefix(6)
                 + olderTreasures.shuffled().prefix(10)
                 + fallbackRecent.shuffled().prefix(6))
            )

            let imageManager = PHCachingImageManager()
            let reqOpts = PHImageRequestOptions()
            reqOpts.deliveryMode = .highQualityFormat
            reqOpts.resizeMode = .fast
            reqOpts.isSynchronous = true
            reqOpts.isNetworkAccessAllowed = false

            var scoredItems: [(score: Int, item: DiscoveredAlbumPhoto)] = []

            for asset in pool {
                var thumb: UIImage? = nil
                imageManager.requestImage(
                    for: asset,
                    targetSize: CGSize(width: 360, height: 360),
                    contentMode: .aspectFill,
                    options: reqOpts
                ) { image, _ in
                    thumb = image
                }
                guard let validThumb = thumb else { continue }

                var score = 0
                let isSameMonthPast: Bool
                let yearBadge: String
                if let created = asset.creationDate {
                    let y = cal.component(.year, from: created)
                    let m = cal.component(.month, from: created)
                    isSameMonthPast = (y < currentYear && m == currentMonth)
                    if isSameMonthPast { score += 40 }
                    if y < currentYear { score += min(30, (currentYear - y) * 5) }
                    yearBadge = "\(y)年\(m)月"
                } else {
                    isSameMonthPast = false
                    yearBadge = "珍藏老照片"
                }

                // Bonus score if Vision quickly sees faces on the thumbnail (group/family photos tell the best stories!)
                let faceCount = Self.quickFaceCount(in: validThumb)
                if faceCount > 0 { score += 35 }

                let subtitle: String
                if isSameMonthPast {
                    subtitle = faceCount > 1 ? "往年此时 · \(faceCount)人暖心合照，点一下聊聊？" : "往年此时的珍贵瞬间，点一下聊聊？"
                } else if faceCount > 1 {
                    subtitle = "翻出这张 \(faceCount) 人合照，聊聊当年的故事吧"
                } else if faceCount == 1 {
                    subtitle = "翻出这张人物留影，点一下开聊"
                } else {
                    subtitle = "相册里还没聊过的一段光阴，点一下开聊"
                }

                scoredItems.append((
                    score,
                    DiscoveredAlbumPhoto(
                        id: asset.localIdentifier,
                        asset: asset,
                        thumbnail: validThumb,
                        yearBadgeText: yearBadge,
                        subtitleText: subtitle,
                        isOnThisDay: isSameMonthPast
                    )
                ))
            }

            let topResults = scoredItems
                .sorted { $0.score > $1.score }
                .prefix(8)
                .map(\.item)

            await MainActor.run {
                self.discoveredPhotos = topResults
                self.currentPhotoIndex = 0
                self.isScanning = false
            }
        }
    }

    nonisolated private static func quickFaceCount(in image: UIImage) -> Int {
        guard let cg = image.cgImage else { return 0 }
        let req = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        try? handler.perform([req])
        return req.results?.count ?? 0
    }
}
