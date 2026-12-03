//
//  TLPhotosPickerViewControllerDelegate.swift
//  TLPhotosPicker
//
//  Created by wade.hawk on 2017. 4. 14..
//  Copyright © 2017년 wade.hawk. All rights reserved.
//

import Photos
import UIKit

public protocol TLPhotosPickerViewControllerDelegate: AnyObject {
    func dismissPhotoPicker(withPHAssets: [PHAsset])
    func dismissPhotoPicker(withTLPHAssets: [TLPHAsset])
    func shouldDismissPhotoPicker(withTLPHAssets: [TLPHAsset]) -> Bool
    func dismissComplete()
    func photoPickerDidCancel()
    func canSelectAsset(phAsset: PHAsset) -> Bool
    func didExceedMaximumNumberOfSelection(picker: TLPhotosPickerViewController)
    func handleNoAlbumPermissions(picker: TLPhotosPickerViewController)
    func handleNoCameraPermissions(picker: TLPhotosPickerViewController)

    // fork patch(原 fe038daa):把 TLPhotoLibraryDelegate 的两个回调转发给外部 delegate。
    // 调用方(BGIM)靠它们在相册加载完成时刷新自己的相册列表并做首屏定位。
    // 上游无等价物,同步上游时不要删。
    func needShowWhenIsEmpty(collection: TLAssetsCollection) -> Bool
    func getEditedImage(with phAsset: PHAsset) -> UIImage?
    func loadCameraRollCollection(collection: TLAssetsCollection)
    func loadCompleteAllCollection(collections: [TLAssetsCollection])
}

extension TLPhotosPickerViewControllerDelegate {
    public func needShowWhenIsEmpty(collection: TLAssetsCollection) -> Bool { false }
    public func getEditedImage(with phAsset: PHAsset) -> UIImage? { nil }
    public func deninedAuthoization() { }
    public func dismissPhotoPicker(withPHAssets: [PHAsset]) { }
    public func dismissPhotoPicker(withTLPHAssets: [TLPHAsset]) { }
    public func shouldDismissPhotoPicker(withTLPHAssets: [TLPHAsset]) -> Bool { return true }
    public func dismissComplete() { }
    public func photoPickerDidCancel() { }
    public func canSelectAsset(phAsset: PHAsset) -> Bool { return true }
    public func didExceedMaximumNumberOfSelection(picker: TLPhotosPickerViewController) { }
    public func handleNoAlbumPermissions(picker: TLPhotosPickerViewController) { }
    public func handleNoCameraPermissions(picker: TLPhotosPickerViewController) { }
    public func loadCameraRollCollection(collection: TLAssetsCollection) { }
    public func loadCompleteAllCollection(collections: [TLAssetsCollection]) { }
}
