/// 媒体目录名。分类由调用方指定，组件不会根据文件扩展名推断或移动文件。
public enum HYMediaType: String, CaseIterable, Sendable {
    /// 语音消息及录音。
    case voice
    /// 图片。
    case image
    /// 视频。
    case video
    /// 文档及普通附件。
    case file
    /// 其他媒体。
    case other
}
