//
//  FetchOptionsIsolationTests.swift
//  TLPhotoPickerTests
//
//  getOption 过去直接返回并就地修改 configure.fetchOption 这个共享实例，每切换一次相册就往
//  它身上多叠一层谓词。表现只有「切得越多越慢」，筛选结果始终正确，所以不会有人报障。
//
//  拷贝的完整性不用手写字段清单来验：手写的检查清单会和实现里手写的拷贝清单漏同一个字段，
//  两边犯同样的错，测试照样绿。这里改成运行时枚举 PHFetchOptions 的属性。
//
//  写这条用例时枚举出来的结果顺带证明了实现该怎么选：PHFetchOptions 在运行时有 9 个 SDK 头文件
//  里没有的可写属性（photoLibrary、changeDetectionCriteria、transientIdentifier、
//  verifiedPersonTypes、highlightCurationType、importantFetchName、sharingFilter、
//  relatedEntityName、relatedRelationshipProperty）。任何手抄的字段清单一上手就已经漏了 9 个，
//  其中 photoLibrary 决定这次查询落在哪个 PHPhotoLibrary 上。所以实现用 copy()——
//  Apple 自己的 copyWithZone: 才知道该带上什么。
//

import ObjectiveC
import Photos
import XCTest
@testable import TLPhotoPicker

final class FetchOptionsIsolationTests: XCTestCase {

    /// 实现用 copy() 拿独立实例，这条把那个前提钉住：PHFetchOptions 必须真的响应 copy(with:)。
    func testFetchOptionsSupportsCopying() {
        XCTAssertTrue(PHFetchOptions.instancesRespond(to: #selector(NSCopying.copy(with:))),
                      "PHFetchOptions 不再支持 copy()，getOption 的拷贝方式要改回逐字段抄")
    }

    /// 调用方持有的那份 options 不能被改。
    func testGetOptionDoesNotMutateCallerOptions() {
        let shared = PHFetchOptions()
        shared.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        var configure = TLPhotosPickerConfigure()
        configure.fetchOption = shared
        configure.allowedVideo = false

        let library = TLPhotoLibrary()
        let produced = library.getOption(configure: configure)

        XCTAssertNil(shared.predicate, "共享实例被叠上了谓词")
        XCTAssertNotNil(produced.predicate, "「非视频」这条过滤没生效")
        XCTAssertFalse(produced === shared, "返回的还是调用方那一份")
    }

    /// 连着取 10 次，谓词不能越叠越厚。修复前第 10 次是 10 层嵌套的 AND。
    func testPredicateDoesNotAccumulateAcrossCalls() {
        let shared = PHFetchOptions()
        var configure = TLPhotosPickerConfigure()
        configure.fetchOption = shared
        configure.allowedVideo = false

        let library = TLPhotoLibrary()
        let first = library.getOption(configure: configure).predicate?.predicateFormat
        var last: String?
        for _ in 0..<9 {
            last = library.getOption(configure: configure).predicate?.predicateFormat
        }

        XCTAssertNotNil(first)
        XCTAssertEqual(last, first, "第 10 次的谓词和第 1 次不一样，说明还在往共享实例上叠")
    }

    /// 拷贝要带上 PHFetchOptions 的每一个可写属性。属性清单是运行时枚举出来的，不是手写的。
    func testEveryWritablePropertyIsCarriedOver() {
        let source = PHFetchOptions()
        var assigned: [String] = []
        var unrecognized: [String] = []

        var count: UInt32 = 0
        guard let properties = class_copyPropertyList(PHFetchOptions.self, &count) else {
            return XCTFail("拿不到 PHFetchOptions 的属性列表")
        }
        defer { free(properties) }

        for index in 0..<Int(count) {
            let property = properties[index]
            let name = String(cString: property_getName(property))
            let attributes = property_getAttributes(property).map { String(cString: $0) } ?? ""
            let parts = attributes.split(separator: ",").map(String.init)
            guard !parts.contains("R") else { continue } // 只读属性不需要拷
            guard let typePart = parts.first, typePart.hasPrefix("T") else { continue }
            let encoding = String(typePart.dropFirst())

            guard let value = Self.valueDifferentFromDefault(forEncoding: encoding,
                                                             current: source.value(forKey: name)) else {
                unrecognized.append("\(name)（类型编码 \(encoding)）")
                continue
            }
            source.setValue(value, forKey: name)
            assigned.append(name)
        }

        // 下限 7 是照 SDK 头文件里那 7 个公开可写属性来的（predicate、sortDescriptors、
        // includeHiddenAssets、includeAllBurstAssets、includeAssetSourceTypes、fetchLimit、
        // wantsIncrementalChangeDetails）。实际覆盖到的比这多得多——属性表是运行时枚举的，
        // 里面还有一批头文件里没有的私有属性，本用例连它们一起写、一起比。
        //
        // 这个数字**不是**拷贝清单——拷贝是 copy() 干的，漏不了。它只防一件事：类型编码解析
        // 哪天坏了，所有属性都被跳过，这条用例悄悄变成恒真。
        XCTAssertGreaterThanOrEqual(assigned.count, 7,
                                   "只覆盖到 \(assigned.count) 个属性（\(assigned)），"
                                    + "剩下这些没认出来：\(unrecognized)")

        var configure = TLPhotosPickerConfigure()
        configure.fetchOption = source
        let produced = TLPhotoLibrary().getOption(configure: configure)

        for name in assigned {
            // predicate 会被 merge 改写，本来就不该等于原值，单独由上面两条用例守
            guard name != "predicate" else { continue }
            XCTAssertEqual(produced.value(forKey: name) as? NSObject,
                           source.value(forKey: name) as? NSObject,
                           "属性 \(name) 没有被带到拷贝上。"
                            + "若 \(name) 是私有属性、而 getOption 的拷贝方式没被改过，"
                            + "先怀疑 SDK 换代（属性表是运行时枚举的，私有属性一并覆盖）")
        }
    }

    /// 按 ObjC 类型编码造一个与当前默认值**不同**的值。
    ///
    /// 「不同」这件事必须由当前值推出来，不能写死：`wantsIncrementalChangeDetails` 默认就是
    /// true，写死 true 的话拷贝漏掉它也照样相等，这条用例就成了恒真。
    ///
    /// 认不出来的编码返回 nil，由用例报错——静默跳过就等于新增字段没被覆盖。
    private static func valueDifferentFromDefault(forEncoding encoding: String, current: Any?) -> Any? {
        switch encoding {
        case "B", "c": // BOOL
            let currentValue = (current as? NSNumber)?.boolValue ?? false
            return NSNumber(value: !currentValue)
        case "q", "Q", "i", "I", "l", "L": // 整型（fetchLimit / includeAssetSourceTypes 之类）
            let currentValue = (current as? NSNumber)?.intValue ?? 0
            return NSNumber(value: currentValue + 7)
        case "@\"NSPredicate\"":
            return NSPredicate(format: "mediaType = %i", PHAssetMediaType.image.rawValue)
        case "@\"NSArray\"":
            return [NSSortDescriptor(key: "creationDate", ascending: true)]
        default:
            return nil
        }
    }
}
