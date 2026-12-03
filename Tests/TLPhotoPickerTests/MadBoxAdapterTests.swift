import UIKit
import XCTest
import TLPhotoPicker

private final class PickerProbe: TLPhotosPickerViewController {
    let customCell = UICollectionViewCell(frame: .zero)
    var selection: IndexPath?
}

// 保留与 MadBox 相同的扩展覆写方式，以验证跨模块的动态派发。
extension PickerProbe {
    override func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        customCell
    }

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        selection = indexPath
    }
}

final class MadBoxAdapterTests: XCTestCase {
    @MainActor func testAdapterUsesPickerOverridesForDisplayAndSelection() {
        let picker = PickerProbe()
        let grid = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout())
        let index = IndexPath(item: 3, section: 0)
        XCTAssertTrue(picker.collectionViewAdapter.collectionView(grid, cellForItemAt: index) === picker.customCell)
        picker.collectionViewAdapter.collectionView(grid, didSelectItemAt: index)
        XCTAssertEqual(picker.selection, index)
    }
}
