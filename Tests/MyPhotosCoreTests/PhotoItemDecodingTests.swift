import XCTest
@testable import MyPhotosCore

final class PhotoItemDecodingTests: XCTestCase {
    private let json = """
    {
      "id": 80716,
      "filename": "IMG_20210723_201314.JPG",
      "filesize": 13078975,
      "folder_id": 1989,
      "indexed_time": 1633867030761,
      "time": 1627071194,
      "type": "photo",
      "owner_user_id": 2,
      "favorite": true,
      "additional": {
        "orientation": 1,
        "resolution": { "height": 4000, "width": 6000 },
        "thumbnail": {
          "cache_key": "80716_1633859830",
          "m": "ready",
          "sm": "ready",
          "xl": "ready",
          "preview": "broken"
        },
        "exif": {
          "camera": "Apple iPhone 13 Pro",
          "lens": "iPhone 13 Pro back camera 5.7mm f/1.5",
          "aperture": "f/1.5",
          "exposure_time": "1/120",
          "iso": 64,
          "focal_length": "5.7 mm"
        },
        "tag": { "id": 3, "name": "旅行" },
        "description": "海边的傍晚。",
        "gps": { "latitude": "31.2304", "longitude": 121.4737 },
        "address": { "city": "上海", "country": "中国", "district": "黄浦区" },
        "person": { "id": 5, "name": "小满" },
        "video_meta": { "duration": 16000 }
      }
    }
    """.data(using: .utf8)!

    func testDecodesSynologyItem() throws {
        let item = try JSONDecoder.synology().decode(PhotoItem.self, from: json)
        XCTAssertEqual(item.id, 80716)
        XCTAssertEqual(item.filename, "IMG_20210723_201314.JPG")
        XCTAssertEqual(item.filesize, 13_078_975)
        XCTAssertEqual(item.folderID, 1989)
        XCTAssertEqual(item.type, .photo)
        XCTAssertTrue(item.favorite == true)
        XCTAssertEqual(item.resolution?.width, 6000)
        XCTAssertEqual(item.resolution?.height, 4000)
        XCTAssertEqual(item.cacheKey, "80716_1633859830")
        XCTAssertEqual(item.exif?.camera, "Apple iPhone 13 Pro")
        XCTAssertEqual(item.exif?.iso, "64")
        XCTAssertEqual(item.exif?.aperture, "f/1.5")
        XCTAssertEqual(item.exif?.exposureTime, "1/120")
        XCTAssertEqual(item.exif?.focalLength, "5.7 mm")
        XCTAssertEqual(item.additional?.tags.first?.name, "旅行")
        XCTAssertEqual(item.additional?.persons.first?.name, "小满")
        XCTAssertEqual(item.additional?.itemDescription, "海边的傍晚。")
        XCTAssertEqual(item.additional?.gps?.latitude ?? 0, 31.2304, accuracy: 0.0001)
        XCTAssertEqual(item.address?.city, "上海")
        XCTAssertEqual(item.address?.displayText, "黄浦区 · 上海 · 中国")
        XCTAssertEqual(item.additional?.videoMeta?.duration, 16)
        XCTAssertEqual(item.aspectRatio, 1.5, accuracy: 0.001)
        XCTAssertEqual(item.baseName, "IMG_20210723_201314")
        XCTAssertEqual(item.fileExtension, "jpg")
    }

    func testCacheKeySeparatesSameIDAndFilenameByCaptureTime() {
        let first = PhotoItem(id: 42, filename: "IMG_0001.JPG",
                              time: Date(timeIntervalSince1970: 1_700_000_000))
        let second = PhotoItem(id: 42, filename: "IMG_0001.JPG",
                               time: Date(timeIntervalSince1970: 1_700_100_000))
        XCTAssertNotEqual(first.cacheKeyString, second.cacheKeyString)
    }

    func testIndexedTimeIsDecodedFromMilliseconds() throws {
        let item = try JSONDecoder.synology().decode(PhotoItem.self, from: json)
        let expected = Date(timeIntervalSince1970: 1_633_867_030.761)
        XCTAssertEqual(item.indexedTime?.timeIntervalSince1970 ?? 0,
                       expected.timeIntervalSince1970, accuracy: 0.01)
        XCTAssertEqual(item.time.timeIntervalSince1970, 1_627_071_194, accuracy: 0.01)
    }

    func testUsesThumbnailUnitIDForMedia() throws {
        let json = """
        {
          "id": 104802, "filename": "IMG_7822.JPG", "time": 1797024438, "type": "photo",
          "additional": {
            "resolution": {"width": 3024, "height": 4032},
            "thumbnail": {"cache_key": "104502_1796997368", "unit_id": 104502,
                          "m": "ready", "sm": "ready", "xl": "ready"}
          }
        }
        """.data(using: .utf8)!
        let item = try JSONDecoder.synology().decode(PhotoItem.self, from: json)
        XCTAssertEqual(item.id, 104_802)
        XCTAssertEqual(item.unitID, 104_502)
        XCTAssertEqual(item.cacheKey, "104502_1796997368")
    }

    func testVideoDurationIsMilliseconds() throws {
        let json = """
        {
          "id": 104805, "filename": "IMG_7819.MOV", "time": 1797024364, "type": "video",
          "additional": {
            "thumbnail": {"unit_id": 104505, "cache_key": "104505_1796997372"},
            "video_meta": {"duration": 24000, "video_codec": "h264"}
          }
        }
        """.data(using: .utf8)!
        let item = try JSONDecoder.synology().decode(PhotoItem.self, from: json)
        XCTAssertEqual(item.duration ?? 0, 24, accuracy: 0.01)
        XCTAssertEqual(DisplayFormat.duration(item.duration), "0:24")
        XCTAssertEqual(item.unitID, 104_505)
    }

    func testDecodesVideoWithoutAdditional() throws {
        let json = """
        {"id": 5, "filename": "MOV_0001.MOV", "time": 1700000000, "type": "video"}
        """.data(using: .utf8)!
        let item = try JSONDecoder.synology().decode(PhotoItem.self, from: json)
        XCTAssertTrue(item.isVideo)
        XCTAssertFalse(item.isLivePhoto)
        XCTAssertNil(item.exif)
        XCTAssertEqual(item.filesize, 0)
    }

    func testDecodesLivePhoto() throws {
        let json = """
        {"id": 6, "filename": "IMG_0006.HEIC", "time": 1700000001, "type": "live", "live_type": "photo"}
        """.data(using: .utf8)!
        let item = try JSONDecoder.synology().decode(PhotoItem.self, from: json)
        XCTAssertTrue(item.isLivePhoto)
        XCTAssertTrue(item.isPhoto)
    }

    func testAlbumFolderAndPersonDecoding() throws {
        let albumJSON = """
        {"id": 8, "name": "冰岛", "item_count": "21", "shared": false, "type": "normal",
         "create_time": 1633947628, "start_time": 1631387203, "end_time": 1631815585}
        """.data(using: .utf8)!
        let album = try JSONDecoder.synology().decode(PhotoAlbum.self, from: albumJSON)
        XCTAssertEqual(album.id, 8)
        XCTAssertEqual(album.itemCount, 21)
        XCTAssertEqual(album.startTime?.timeIntervalSince1970, 1_631_387_203)
        XCTAssertFalse(album.isConditionAlbum)

        let folderJSON = """
        {"id": 1989, "name": "/2021/07 Trip", "parent": 74, "shared": false}
        """.data(using: .utf8)!
        let folder = try JSONDecoder.synology().decode(PhotoFolder.self, from: folderJSON)
        XCTAssertEqual(folder.displayName, "07 Trip")
        XCTAssertEqual(folder.depth, 1)
        XCTAssertEqual(folder.parentID, 74)

        let personJSON = """
        {"id": 700, "name": "小满", "item_count": "12", "cover": 42,
         "additional": {"thumbnail": {"cache_key": "52387_1627687749"}}}
        """.data(using: .utf8)!
        let person = try JSONDecoder.synology().decode(PhotoPerson.self, from: personJSON)
        XCTAssertEqual(person.displayName, "小满")
        XCTAssertEqual(person.itemCount, 12)
        XCTAssertEqual(person.coverID, 42)
        XCTAssertEqual(person.thumbnailCacheKey, "52387_1627687749")
    }
}
