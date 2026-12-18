import Foundation
import UIKit
import Vision

/// 一行 OCR 结果。height 是文字框高度（归一化坐标），用来判断字号大小。
struct RecognizedTextLine {
let text: String
let height: CGFloat
}

struct RecognizedExpiry: Equatable {
let year: Int
let month: Int
let day: Int?
}

struct RecognizedMedicineInfo {
var name: String?
var specification: String?
var expiry: RecognizedExpiry?

var isEmpty: Bool {
name == nil && specification == nil && expiry == nil
}
}

/// 用 iOS 自带 Vision 离线识别药盒照片上的文字，再解析出药名、规格、有效期。
enum MedicineTextRecognizer {
/// 在后台识别，结果回调到主线程。
static func recognize(image: UIImage, completion: @escaping (RecognizedMedicineInfo) -> Void) {
guard let cgImage = image.cgImage else {
DispatchQueue.main.async { completion(RecognizedMedicineInfo())}
return
}
let orientation = CGImagePropertyOrientation(image.imageOrientation)
DispatchQueue.global(qos: .userInitiated).async {
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.recognitionLanguages = ["zh-Hans", "en-US"]
request.usesLanguageCorrection = true

let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
var lines: [RecognizedTextLine] = []
if (try? handler.perform([request])) != nil,
let observations = request.results {
lines = observations.compactMap { observation in
guard let candidate = observation.topCandidates(1).first else { return nil}
return RecognizedTextLine(text: candidate.string, height: observation.boundingBox.height)
}
}
let info = MedicineTextParser.parse(lines: lines)
DispatchQueue.main.async { completion(info)}
}
}
}

private extension CGImagePropertyOrientation {
init(_ orientation: UIImage.Orientation) {
switch orientation {
case .up: self = .up
case .upMirrored: self = .upMirrored
case .down: self = .down
case .downMirrored: self = .downMirrored
case .left: self = .left
case .leftMirrored: self = .leftMirrored
case .right: self = .right
case .rightMirrored: self = .rightMirrored
@unknown default: self = .up
}
}
}

/// 纯解析逻辑：从 OCR 文字行里挑药名、规格、有效期。独立成函数便于审查和调整。
enum MedicineTextParser {
static func parse(lines rawLines: [RecognizedTextLine]) -> RecognizedMedicineInfo {
let lines = rawLines
.map { RecognizedTextLine(text: normalize($0.text), height: $0.height)}
.filter {!$0.text.isEmpty}
guard !lines.isEmpty else { return RecognizedMedicineInfo()}

var info = RecognizedMedicineInfo()
info.expiry = parseExpiry(lines: lines)
info.specification = parseSpecification(lines: lines)
info.name = parseName(lines: lines)
return info
}

// MARK: - 有效期

private static let expiryKeywords = ["有效期", "失效期", "到期日", "到期", "EXP"]
private static let nonExpiryKeywords = ["生产日期", "生产批号", "产品批号", "批号", "批准日期"]

private static func parseExpiry(lines: [RecognizedTextLine]) -> RecognizedExpiry? {
// 先找带「有效期」等字样的行，日期可能在同一行，也可能在下一行。
for (index, line) in lines.enumerated() {
let upper = line.text.uppercased()
guard expiryKeywords.contains(where: { upper.contains($0)}) else { continue}
if let expiry = extractDates(from: line.text, allowCompact: true).first {
return expiry
}
if index + 1 < lines.count,
let expiry = extractDates(from: lines[index + 1].text, allowCompact: true).first {
return expiry
}
}

// 没有关键词时，收集裸日期，排除生产日期/批号行，取最晚的一个（有效期通常最晚）。
var candidates: [RecognizedExpiry] = []
for line in lines where !nonExpiryKeywords.contains(where: { line.text.contains($0)}) {
candidates.append(contentsOf: extractDates(from: line.text, allowCompact: false))
}
return candidates.max { lhs, rhs in
(lhs.year, lhs.month, lhs.day ?? 28) < (rhs.year, rhs.month, rhs.day ?? 28)
}
}

private static func extractDates(from text: String, allowCompact: Bool) -> [RecognizedExpiry] {
var results: [RecognizedExpiry] = []
// 带日的格式优先，避免 yyyy-MM 把 yyyy-MM-dd 截成年月。
let dayPatterns = [
#"(20\d{2})\s*年\s*(1[0-2]|0?[1-9])\s*月\s*(3[01]|[12]\d|0?[1-9])\s*[日号]?"#,
#"(20\d{2})\s*[-/.]\s*(1[0-2]|0?[1-9])\s*[-/.]\s*(3[01]|[12]\d|0?[1-9])"#
]
for pattern in dayPatterns {
for groups in matches(pattern: pattern, in: text) where groups.count >= 4 {
if let expiry = makeExpiry(year: groups[1], month: groups[2], day: groups[3]) {
results.append(expiry)
}
}
}
if !results.isEmpty { return results}

let monthPatterns = [
#"(20\d{2})\s*年\s*(1[0-2]|0?[1-9])\s*月(?!\s*\d+\s*[日号])"#,
#"(20\d{2})\s*[-/.]\s*(1[0-2]|0?[1-9])(?!\s*[-/.]\s*\d)"#
]
for pattern in monthPatterns {
for groups in matches(pattern: pattern, in: text) where groups.count >= 3 {
if let expiry = makeExpiry(year: groups[1], month: groups[2], day: nil) {
results.append(expiry)
}
}
}
if !results.isEmpty { return results}

if allowCompact {
// 紧挨着「有效期」写的 yyyyMM，如「有效期至202712」。
for groups in matches(pattern: #"(20\d{2})(1[0-2]|0[1-9])(?!\d)"#, in: text) where groups.count >= 3 {
if let expiry = makeExpiry(year: groups[1], month: groups[2], day: nil) {
results.append(expiry)
}
}
}
return results
}

private static func makeExpiry(year: String, month: String, day: String?) -> RecognizedExpiry? {
guard let yearValue = Int(year), let monthValue = Int(month),
(2015...2045).contains(yearValue), (1...12).contains(monthValue) else {
return nil
}
var dayValue: Int?
if let day {
guard let parsedDay = Int(day), (1...31).contains(parsedDay) else { return nil}
// 校验日期真实存在（如 2 月 30 日不存在）。
let calendar = Calendar.current
guard let date = calendar.date(from: DateComponents(year: yearValue, month: monthValue, day: parsedDay)) else {
return nil
}
let components = calendar.dateComponents([.year,.month,.day], from: date)
guard components.year == yearValue, components.month == monthValue, components.day == parsedDay else {
return nil
}
dayValue = parsedDay
}
return RecognizedExpiry(year: yearValue, month: monthValue, day: dayValue)
}

// MARK: - 规格

private static let specificationPatterns = [
// 0.3g/粒×24粒、10mg/片*30片
#"\d+(?:\.\d+)?\s*(?:mg|g|ml|μg|ug|iu|万单位|单位)\s*(?:/|每)\s*(?:片|粒|袋|支|丸|ml|g)(?:\s*[×xX*]\s*\d+\s*(?:片|粒|袋|支|瓶|丸|贴|板)?)?"#,
// 0.3g×24片、100ml×6支
#"\d+(?:\.\d+)?\s*(?:mg|g|ml|μg|ug|iu|万单位|单位)\s*[×xX*]\s*\d+\s*(?:片|粒|袋|支|瓶|丸|贴|板)?"#,
// 24片/盒、10支/盒
#"\d+\s*(?:片|粒|袋|支|贴|丸)\s*/\s*(?:盒|瓶|板)"#,
// 100ml、0.25g、10mg
#"\d+(?:\.\d+)?\s*(?:mg|ml|g|μg|ug|iu)\b"#
]

private static func parseSpecification(lines: [RecognizedTextLine]) -> String? {
for pattern in specificationPatterns {
for line in lines {
if let match = firstMatch(pattern: pattern, in: line.text) {
return match
.replacingOccurrences(of: " ", with: "")
.replacingOccurrences(of: "*", with: "×")
}
}
}
return nil
}

// MARK: - 药名

private static let dosageForms = [
"口服溶液", "口服液", "滴眼液", "滴鼻液", "注射液", "胶囊", "颗粒",
"软膏", "乳膏", "喷雾剂", "喷雾", "糖浆", "合剂", "片剂", "散剂",
"片", "丸", "散", "贴", "膏", "栓", "酊", "露", "丹"
]

private static let nameExclusions = [
"有效期", "生产日期", "生产批号", "产品批号", "批号", "批准文号", "国药准字",
"有限公司", "制药", "药业", "说明书", "用法用量", "贮藏", "规格", "条码",
"请仔细阅读", "不良反应", "禁忌", "注意事项", "成分", "性状", "功能主治"
]

private static func parseName(lines: [RecognizedTextLine]) -> String? {
let candidates = lines.filter { line in
let text = line.text
guard chineseCount(in: text) >= 2, text.count <= 40 else { return false}
guard !nameExclusions.contains(where: { text.contains($0)}) else { return false}
// 数字占比太高的多半是批号/条码，不是药名。
let digitCount = text.filter { $0.isNumber}.count
return digitCount * 2 < text.count
}
guard !candidates.isEmpty else { return nil}

// 优先含剂型词的行（字号最大的那行）；没有则取字号最大的中文行。
let withForm = candidates.filter { line in
dosageForms.contains(where: { line.text.contains($0)})
}
let pool = withForm.isEmpty ? candidates : withForm
guard let best = pool.max(by: { $0.height < $1.height}) else { return nil}

let cleaned = cleanName(best.text)
return cleaned.count >= 2 ? cleaned : nil
}

private static func cleanName(_ text: String) -> String {
var result = text
// 去掉规格部分，如「布洛芬缓释胶囊0.3g×24片」→「布洛芬缓释胶囊」。
for pattern in specificationPatterns {
result = replace(pattern: pattern, in: result, with: "")
}
result = result
.replacingOccurrences(of: " ", with: "")
.trimmingCharacters(in: CharacterSet(charactersIn: "[]()（）:：,，.。·-—|/\\"))
return result
}

// MARK: - 工具

/// 全角数字/标点转半角，方便正则匹配。
private static func normalize(_ text: String) -> String {
var result = ""
for scalar in text.unicodeScalars {
switch scalar.value {
case 0xFF10...0xFF19: // ０-９
if let converted = UnicodeScalar(scalar.value - 0xFF10 + 0x30) {
result.unicodeScalars.append(converted)
}
case 0xFF0E: result.append(".") // ．
case 0xFF0F: result.append("/") // ／
case 0xFF0D: result.append("-") // －
case 0x00D7, 0x2715: result.append("×")
default:
result.unicodeScalars.append(scalar)
}
}
return result.trimmingCharacters(in: .whitespacesAndNewlines)
}

private static func chineseCount(in text: String) -> Int {
text.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value)}.count
}

/// 返回所有匹配的捕获组（每组第一个元素是整个匹配）。
private static func matches(pattern: String, in text: String) -> [[String]] {
guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
return []
}
let range = NSRange(text.startIndex..., in: text)
return regex.matches(in: text, range: range).map { match in
(0..<match.numberOfRanges).map { index in
let groupRange = match.range(at: index)
guard groupRange.location != NSNotFound,
let swiftRange = Range(groupRange, in: text) else {
return ""
}
return String(text[swiftRange])
}
}
}

private static func firstMatch(pattern: String, in text: String) -> String? {
matches(pattern: pattern, in: text).first?.first
}

private static func replace(pattern: String, in text: String, with template: String) -> String {
guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
return text
}
let range = NSRange(text.startIndex..., in: text)
return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
}
}
