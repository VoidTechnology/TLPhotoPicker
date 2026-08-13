//
//  PublicSurfaceTests.swift
//  TLPhotoPickerTests
//
//  这个文件故意用**普通 import**（不是 `@testable import`），所以只看得见 public / open 的东西。
//  它把调用方（BGIM 的 `ImagePickerViewController` / `ImagePickerCollectionViewCell`）实际用到的
//  公开面逐项写出来：任何一项掉出 public，这个文件就编不过 —— 库侧就拦住了，不必等 App 侧构建
//  几分钟后才发现。
//
//  为什么需要它：本仓有三个上游没有的 patch（放开访问权限、转发 TLPhotoLibraryDelegate 两个回调、
//  focusFirstCollectionPredicate）。同步上游时上游重构会把它们盖掉，而**盖掉的表现不是报错，
//  是 App 侧下一次构建才失败**——那时人已经在改别的东西了。
//
//  这里**故意不包含**两处已经被上游搬走的成员：`collectionView(_:cellForItemAt:)` 与
//  `collectionView(_:didSelectItemAt:)`（现在在 TLCollectionViewAdapter 里）。它们属于 App 侧
//  适配工作，不该由库侧偷偷补回一个 VC 版本来掩盖——见 #27 的 App 侧适配清单。
//

import Photos
import UIKit
import XCTest
import TLPhotoPicker

/// 编译即断言：这个子类做的事就是 BGIM 那个子类做的事。
private final class SurfaceProbePicker: TLPhotosPickerViewController {

    /// BGIM 靠 didSet 同步自己的已选模型
    override var selectedAssets: [TLPHAsset] {
        didSet { _ = selectedAssets.count }
    }

    func configureLikeBGIM() {
        configure.usedCameraButton = false
        configure.numberOfColumn = 4
        configure.minimumLineSpacing = 3
        configure.minimumInteritemSpacing = 3
        configure.maxSelectedAssets = 9
        configure.nibSet = (nibName: "ImagePickerCollectionViewCell", bundle: Bundle.main)
        configure.autoPlay = false
        configure.allowedVideo = false
        configure.fetchOption = PHFetchOptions()
        configure.fetchCollectionTypes = [(.smartAlbum, .smartAlbumUserLibrary)]
        // fork patch：扫码路径靠它直接落在指定相册上
        configure.focusFirstCollectionPredicate = { $0.phAssetCollection?.localizedTitle == "x" }
    }

    func touchOutletsLikeBGIM() {
        navigationBar.isHidden = true
        navigationBarTopConstraint.constant = 30
        collectionView.contentInset.bottom = 50
        collectionView.collectionViewLayout = UICollectionViewFlowLayout()
    }

    /// fork patch：collections / focusedCollection / photoLibrary 对外可读
    func readStateLikeBGIM() {
        _ = collections.count
        guard let collection = collections.first else { return }
        _ = collection.phAssetCollection
        _ = collection.useCameraButton
        _ = collection.fetchResult?.count
        _ = collection.getAsset(at: 0)
        _ = collection.getTLAsset(at: IndexPath(item: 0, section: 0))
        _ = collection.sections?.count
        _ = focusedCollection?.fetchResult?.count
        if let phAsset = collection.getAsset(at: 0) {
            photoLibrary.imageAsset(asset: phAsset, size: .zero) { _, _ in }
        }
    }

    /// fork patch：getSelectedAssets 在上游被挪进 adapter 且设为 private，这里保留公开入口
    func selectionHelpersLikeBGIM(cell: TLPhotoCollectionViewCell, indexPath: IndexPath) {
        if let asset = focusedCollection?.getTLAsset(at: indexPath), let selected = getSelectedAssets(asset) {
            _ = selected.selectedOrder
        }
        toggleSelection(for: cell, at: indexPath)
    }

    func reloadHelpersLikeBGIM(phAsset: PHAsset) {
        findIndexAndReloadCells(phAsset: phAsset)
    }

    /// BGIM 覆写的是这三个 UITableView 方法并调 super
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return super.tableView(tableView, numberOfRowsInSection: section)
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        return super.tableView(tableView, cellForRowAt: indexPath)
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        super.tableView(tableView, didSelectRowAt: indexPath)
    }
}

/// BGIM 的 cell 也是子类化上来的
private final class SurfaceProbeCell: TLPhotoCollectionViewCell {
    func touchMembersLikeBGIM() {
        _ = selectedAsset
        _ = orderLabel
        _ = imageView
    }
}

/// fork patch：TLPhotoLibraryDelegate 的两个回调要转发到外部 delegate。
/// 这个类型只要能声明成功，就说明协议里那两个方法还在。
private final class SurfaceProbeDelegate: TLPhotosPickerViewControllerDelegate {
    var loadedCameraRoll = false
    var loadedAll = false

    func loadCameraRollCollection(collection: TLAssetsCollection) {
        loadedCameraRoll = true
    }

    func loadCompleteAllCollection(collections: [TLAssetsCollection]) {
        loadedAll = true
    }
}

final class PublicSurfaceTests: XCTestCase {

    /// **这条用例没有运行期断言，保护落在「这个文件能不能编过」上。**
    ///
    /// 上面那几个 probe 类型才是判据：普通 import 之下，任何一项掉出 public 都是编译错误。
    /// 这里把它们各引用一次，是为了让「删掉 probe」变成一次显式的删除动作，而不是
    /// 「反正没人用」的顺手清理。加 `XCTAssertTrue(X.self is Y.Type)` 这类断言没有意义，
    /// 编译器会直接告诉你它恒真。
    func testPublicSurfaceIsPinnedAtCompileTime() {
        _ = SurfaceProbePicker.self
        _ = SurfaceProbeCell.self
        _ = SurfaceProbeDelegate.self
        _ = MinimalDelegate.self
    }
}

/// 只实现协议里「上游本来就有」的那一个方法：如果转发的两个方法没有默认实现，这里编不过——
/// 也就是说这个类型的存在本身，就是「加 patch 没有强迫既有调用方改代码」这条的判据。
private final class MinimalDelegate: TLPhotosPickerViewControllerDelegate {
    func dismissPhotoPicker(withTLPHAssets: [TLPHAsset]) { }
}
