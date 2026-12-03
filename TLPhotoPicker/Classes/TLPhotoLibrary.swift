//
//  TLPhotoLibrary.swift
//  TLPhotosPicker
//
//  Created by wade.hawk on 2017. 5. 3..
//  Copyright © 2017년 wade.hawk. All rights reserved.
//

import UIKit
import Photos

protocol TLPhotoLibraryDelegate: AnyObject {
    func loadCameraRollCollection(collection: TLAssetsCollection)
    func needShowWhenIsEmpty(collection: TLAssetsCollection) -> Bool
    func loadCompleteAllCollection(collections: [TLAssetsCollection])
}

public class TLPhotoLibrary {

    weak var delegate: TLPhotoLibraryDelegate? = nil

    // Shared image manager for efficient memory usage and cache reuse.
    // Instance methods use the lazy var, while class methods use this shared instance.
    private static let sharedImageManager = PHCachingImageManager()

    lazy var imageManager: PHCachingImageManager = {
        return PHCachingImageManager()
    }()
    var limitMode: Bool = false
    var assetCollections: [PHFetchResult<PHAssetCollection>] = []
    var albums: PHFetchResult<PHCollection>? = nil
    
    deinit {
        //        print("deinit TLPhotoLibrary")
    }
    
    @discardableResult
    public func livePhotoAsset(asset: PHAsset, size: CGSize = CGSize(width: 720, height: 1280), progressBlock: Photos.PHAssetImageProgressHandler? = nil, completionBlock:@escaping (PHLivePhoto,Bool)-> Void ) -> PHImageRequestID {
        let options = PHLivePhotoRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = true
        options.progressHandler = progressBlock
        let scale = min(UIScreen.main.scale,2)
        let targetSize = CGSize(width: size.width*scale, height: size.height*scale)
        let requestID = self.imageManager.requestLivePhoto(for: asset, targetSize: targetSize, contentMode: .aspectFill, options: options) { (livePhoto, info) in
            let complete = (info?["PHImageResultIsDegradedKey"] as? Bool) == false
            if let livePhoto = livePhoto {
                completionBlock(livePhoto,complete)
            }
        }
        return requestID
    }
    
    @discardableResult
    public func videoAsset(asset: PHAsset, size: CGSize = CGSize(width: 720, height: 1280), progressBlock: Photos.PHAssetImageProgressHandler? = nil, completionBlock:@escaping (AVPlayerItem?, [AnyHashable : Any]?) -> Void ) -> PHImageRequestID {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        options.progressHandler = progressBlock
        let requestID = self.imageManager.requestPlayerItem(forVideo: asset, options: options, resultHandler: { playerItem, info in
            completionBlock(playerItem,info)
        })
        return requestID
    }
    
    @discardableResult
    public func imageAsset(asset: PHAsset, size: CGSize = CGSize(width: 160, height: 160), options: PHImageRequestOptions? = nil, completionBlock:@escaping (UIImage,Bool)-> Void ) -> PHImageRequestID {
        var options = options
        if options == nil {
            options = PHImageRequestOptions()
            options?.isSynchronous = false
            options?.resizeMode = .exact
            options?.deliveryMode = .opportunistic
            options?.isNetworkAccessAllowed = true
        }
        let scale = min(UIScreen.main.scale,2)
        let targetSize = CGSize(width: size.width*scale, height: size.height*scale)
        let requestID = self.imageManager.requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFill, options: options) { image, info in
            let complete = (info?["PHImageResultIsDegradedKey"] as? Bool) == false
            if let image = image {
                completionBlock(image,complete)
            }
        }
        return requestID
    }
    
    func cancelPHImageRequest(requestID: PHImageRequestID) {
        self.imageManager.cancelImageRequest(requestID)
    }
    
    @discardableResult
    class func cloudImageDownload(asset: PHAsset, size: CGSize = PHImageManagerMaximumSize, progressBlock: @escaping (Double) -> Void, completionBlock:@escaping (UIImage?)-> Void ) -> PHImageRequestID {
        let options = PHImageRequestOptions()
        options.isSynchronous = false
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .opportunistic
        options.version = .current
        options.resizeMode = .exact
        options.progressHandler = { (progress,error,stop,info) in
            progressBlock(progress)
        }
        let requestID = sharedImageManager.requestImageDataAndOrientation(for: asset, options: options) { (imageData, dataUTI, orientation, info) in
            if let data = imageData,let _ = info {
                completionBlock(UIImage(data: data))
            }else{
                completionBlock(nil)//error
            }
        }
        return requestID
    }
    
    @discardableResult
    class func fullResolutionImageData(asset: PHAsset) -> UIImage? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.resizeMode = .none
        options.isNetworkAccessAllowed = true
        options.version = .current
        var image: UIImage? = nil
        _ = sharedImageManager.requestImageDataAndOrientation(for: asset, options: options) { (imageData, dataUTI, orientation, info) in
            if let data = imageData {
                image = UIImage(data: data)
            }
        }
        return image
    }

    /// Asynchronously load full resolution image data for a PHAsset.
    /// This method does not block the calling thread.
    /// - Parameter asset: The PHAsset to load image data from
    /// - Returns: UIImage if successful, nil otherwise
    @available(iOS 13.0, *)
    class func fullResolutionImageData(asset: PHAsset) async -> UIImage? {
        return await withCheckedContinuation { continuation in
            continuation.resume(returning: fullResolutionImageData(asset: asset))
        }
    }
}

extension PHFetchOptions {
    func merge(predicate: NSPredicate) {
        if let storePredicate = self.predicate {
            self.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [storePredicate, predicate])
        }else {
            self.predicate = predicate
        }
    }
}

//MARK: - Load Collection
extension TLPhotoLibrary {
    /// The sort order assets are fetched in. `nil` means Photos' unspecified default order.
    static func sortDescriptors(configure: TLPhotosPickerConfigure) -> [NSSortDescriptor]? {
        if let fetchOption = configure.fetchOption {
            return fetchOption.sortDescriptors
        }
        return [NSSortDescriptor(key: "creationDate", ascending: false)]
    }

    func getOption(configure: TLPhotosPickerConfigure) -> PHFetchOptions {
        let options: PHFetchOptions
        if let fetchOption = configure.fetchOption {
            // 必须用一份独立实例:下面的 merge(predicate:) 是就地改 options 的,而
            // configure.fetchOption 是调用方持有的共享实例。改它的话每调一次 getOption 就
            // 多叠一层同样的谓词(切一次相册调一次),切得越多查询越慢。筛选结果不变,
            // 所以不会有人报障。
            //
            // 用 copy() 而不是手抄字段清单:PHFetchOptions 自己声明了 NSCopying
            // (Photos/PHFetchOptions.h),而且它在运行时有 9 个头文件里没有的可写属性
            // (photoLibrary、changeDetectionCriteria 等,清单见 FetchOptionsIsolationTests),
            // 手抄的清单一上手就已经漏了 9 个。
            //
            // 头文件里 NSCopying 没有版本标注,但同一个头文件对逐个属性都标了 API_AVAILABLE,
            // 所以这里仍然先问一次 responds:拷不出来就退回修复前的行为,宁可慢也不能崩、
            // 更不能改筛选结果。
            if fetchOption.responds(to: #selector(NSCopying.copy(with:))),
                let copied = fetchOption.copy() as? PHFetchOptions {
                options = copied
            }else {
                assertionFailure("PHFetchOptions.copy() 失效,getOption 退回了就地修改共享实例")
                options = fetchOption
            }
        }else {
            options = PHFetchOptions()
            options.sortDescriptors = TLPhotoLibrary.sortDescriptors(configure: configure)
        }
        if let mediaType = configure.mediaType {
            let mediaPredicate = NSPredicate(format: "mediaType = %i", mediaType.rawValue)
            options.merge(predicate: mediaPredicate)
        }
        if configure.allowedVideo == false {
            let notVideoPredicate = NSPredicate(format: "mediaType != %i", PHAssetMediaType.video.rawValue)
            options.merge(predicate: notVideoPredicate)
        }
        if configure.allowedLivePhotos == false {
            let notLivePhotoPredicate = NSPredicate(format: "NOT ((mediaSubtype & %d) != 0)", PHAssetMediaSubtype.photoLive.rawValue)
            options.merge(predicate: notLivePhotoPredicate)
        }
        if let maxVideoDuration = configure.maxVideoDuration {
            let durationPredicate = NSPredicate(format: "duration < %f", maxVideoDuration)
            options.merge(predicate: durationPredicate)
        }
        return options
    }
    
    func fetchResult(collection: TLAssetsCollection?, configure: TLPhotosPickerConfigure) -> PHFetchResult<PHAsset>? {
        guard let phAssetCollection = collection?.phAssetCollection else { return nil }
        let options = getOption(configure: configure)
        return PHAsset.fetchAssets(in: phAssetCollection, options: options)
    }
    
    func fetchCollection(configure: TLPhotosPickerConfigure) {
        self.albums = nil
        self.assetCollections = []
        let useCameraButton = configure.usedCameraButton
        let options = getOption(configure: configure)
        let fetchCollectionOption = configure.fetchCollectionOption
        
        func getAlbum(subType: PHAssetCollectionSubtype, result: inout [TLAssetsCollection]) {
            let collectionOption = fetchCollectionOption[.assetCollections(.album)]
            let fetchCollection = PHAssetCollection.fetchAssetCollections(with: .album,
                                                                          subtype: subType,
                                                                          options: collectionOption)
            self.assetCollections.append(fetchCollection)
            var collections = [PHAssetCollection]()
            fetchCollection.enumerateObjects { (collection, index, _) in 
                if configure.allowedAlbumCloudShared == false && collection.assetCollectionSubtype == .albumCloudShared {
                }else {
                    collections.append(collection)
                }
            }
            for collection in collections {
                if !result.contains(where: { $0.localIdentifier == collection.localIdentifier }) {
                    var assetsCollection = TLAssetsCollection(collection: collection)
                    assetsCollection.title = configure.customLocalizedTitle[assetsCollection.title] ?? assetsCollection.title
                    assetsCollection.fetchResult = PHAsset.fetchAssets(in: collection, options: options)
                    if assetsCollection.count > 0 || delegate?.needShowWhenIsEmpty(collection: assetsCollection) == true {
                        result.append(assetsCollection)
                    }
                }
            }
        }
        
        @discardableResult
        func getSmartAlbum(subType: PHAssetCollectionSubtype,
                           useCameraButton: Bool = false,
                           result: inout [TLAssetsCollection])
            -> TLAssetsCollection?
        {
            let collectionOption = fetchCollectionOption[.assetCollections(.smartAlbum)]
            let fetchCollection = PHAssetCollection.fetchAssetCollections(with: .smartAlbum,
                                                                          subtype: subType,
                                                                          options: collectionOption)
            self.assetCollections.append(fetchCollection)
            if
                let collection = fetchCollection.firstObject,
                result.contains(where: { $0.localIdentifier == collection.localIdentifier }) == false
            {
                var assetsCollection = TLAssetsCollection(collection: collection)
                assetsCollection.title = configure.customLocalizedTitle[assetsCollection.title] ?? assetsCollection.title
                assetsCollection.fetchResult = PHAsset.fetchAssets(in: collection, options: options)
                if assetsCollection.count > 0 || useCameraButton || delegate?.needShowWhenIsEmpty(collection: assetsCollection) == true {
                    result.append(assetsCollection)
                    return assetsCollection
                }
            }
            return nil
        }
        if let fetchCollectionTypes = configure.fetchCollectionTypes {
            DispatchQueue.global(qos: .userInteractive).async { [weak self] in
                var assetCollections = [TLAssetsCollection]()
                for (type,subType) in fetchCollectionTypes {
                    if type == .smartAlbum {
                        let smartAlbum = getSmartAlbum(subType: subType, result: &assetCollections)
                        // 「最近项目」单独先交出去。等全部相册扫完才回调的话,首屏空白的时长由
                        // 用户有多少个自建相册、库有多大决定;首屏其实只用得到这一个相册。
                        // 相册列表的种类与顺序仍然完全由后面那次 loadCompleteAllCollection 决定,
                        // 这里不改 assetCollections 的内容,只是提前交出其中一项。
                        if subType == .smartAlbumUserLibrary, let cameraRoll = smartAlbum {
                            DispatchQueue.main.async {
                                self?.delegate?.loadCameraRollCollection(collection: cameraRoll)
                            }
                        }
                    }else {
                        getAlbum(subType: subType, result: &assetCollections)
                    }
                }
                DispatchQueue.main.async {
                    self?.delegate?.loadCompleteAllCollection(collections: assetCollections)
                }
            }
        }else {
            DispatchQueue.global(qos: .userInteractive).async { [weak self] in
                var assetCollections = [TLAssetsCollection]()
                
                //Recents
                let recentsCollection = getSmartAlbum(subType: .smartAlbumUserLibrary,
                                                      useCameraButton: useCameraButton,
                                                      result: &assetCollections)
                if var cameraRoll = recentsCollection {
                    cameraRoll.title = configure.customLocalizedTitle[cameraRoll.title] ?? cameraRoll.title
                    cameraRoll.useCameraButton = useCameraButton
                    assetCollections[0] = cameraRoll
                    DispatchQueue.main.async {
                        self?.delegate?.loadCameraRollCollection(collection: cameraRoll)
                    }
                }
                //Screenshots
                getSmartAlbum(subType: .smartAlbumScreenshots, result: &assetCollections)
                //Selfies
                getSmartAlbum(subType: .smartAlbumSelfPortraits, result: &assetCollections)
                //Panoramas
                getSmartAlbum(subType: .smartAlbumPanoramas, result: &assetCollections)
                //Favorites
                getSmartAlbum(subType: .smartAlbumFavorites, result: &assetCollections)
                //CloudShared
                getSmartAlbum(subType: .albumCloudShared, result: &assetCollections)
                //get all another albums
                getAlbum(subType: .any, result: &assetCollections)
                if configure.allowedVideo {
                    //Videos
                    getSmartAlbum(subType: .smartAlbumVideos, result: &assetCollections)
                }
                //Album
                let collectionOption = fetchCollectionOption[.topLevelUserCollections]
                let albumsResult = PHCollectionList.fetchTopLevelUserCollections(with: collectionOption)
                self?.albums = albumsResult
                albumsResult.enumerateObjects({ (collection, index, stop) -> Void in
                    guard let collection = collection as? PHAssetCollection else { return }
                    var assetsCollection = TLAssetsCollection(collection: collection)
                    assetsCollection.title = configure.customLocalizedTitle[assetsCollection.title] ?? assetsCollection.title
                    assetsCollection.fetchResult = PHAsset.fetchAssets(in: collection, options: options)
                    if assetsCollection.count > 0 || self?.delegate?.needShowWhenIsEmpty(collection: assetsCollection) == true, !assetCollections.contains(where: { $0.localIdentifier == collection.localIdentifier }) {
                        assetCollections.append(assetsCollection)
                    }
                })
                
                DispatchQueue.main.async {
                    self?.delegate?.loadCompleteAllCollection(collections: assetCollections)
                }
            }
        }
    }
}

