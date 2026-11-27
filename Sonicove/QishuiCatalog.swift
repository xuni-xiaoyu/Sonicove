import Foundation

/// 汽水音乐的「伪目录」：汽水没有公开的歌单 / 榜单 / 歌手接口，
/// 唯一可用的是 `search`（一次最多 30 条，翻页无效）。
/// 因此用分类 + 一组真实关键词轮换来拼出推荐流，效果接近平台主页。
struct QishuiGenre: Identifiable, Hashable {
    let id: String
    let name: String
    /// 该分类下的关键词池，换一批时按窗口滚动取用
    let keywords: [String]
}

enum QishuiCatalog {
    /// 每次取几个关键词合并成一批（3 组 × 30 条 ≈ 90 首，去重后通常 70+ 首）
    static let keywordsPerBatch = 3

    static let genres: [QishuiGenre] = [
        QishuiGenre(id: "hot", name: "热歌", keywords: [
            "热歌", "抖音热歌", "热门歌曲", "全网热歌", "循环单曲", "爆火", "女声热歌", "男声热歌", "神曲"
        ]),
        QishuiGenre(id: "new", name: "新歌", keywords: [
            "新歌", "最新歌曲", "新歌推荐", "本月新歌", "新歌速递", "新发单曲", "首发"
        ]),
        QishuiGenre(id: "pop", name: "流行", keywords: [
            "流行", "流行音乐", "华语流行", "流行女声", "流行男声", "欧美人气", "流行金曲"
        ]),
        QishuiGenre(id: "rap", name: "说唱", keywords: [
            "说唱", "rap", "中文说唱", "嘻哈", "说唱歌手", "trap", "嘻哈说唱"
        ]),
        QishuiGenre(id: "edm", name: "电音", keywords: [
            "电音", "DJ", "电子音乐", "蹦迪", "电音舞曲", "remix", "夜店"
        ]),
        QishuiGenre(id: "guofeng", name: "国风", keywords: [
            "国风", "古风", "国风音乐", "戏腔", "古风歌曲", "民族风", "古风纯音乐"
        ]),
        QishuiGenre(id: "cantonese", name: "粤语", keywords: [
            "粤语歌", "粤语经典", "粤语老歌", "港乐", "粤语流行", "粤语金曲"
        ]),
        QishuiGenre(id: "retro", name: "怀旧", keywords: [
            "怀旧金曲", "经典老歌", "90年代", "80年代", "老歌", "回忆杀", "千禧年金曲"
        ]),
        QishuiGenre(id: "folk", name: "民谣", keywords: [
            "民谣", "民谣歌曲", "独立民谣", "吉他民谣", "小清新", "校园民谣"
        ]),
        QishuiGenre(id: "rock", name: "摇滚", keywords: [
            "摇滚", "摇滚乐", "中文摇滚", "乐队", "朋克", "重金属"
        ]),
        QishuiGenre(id: "heal", name: "治愈", keywords: [
            "治愈", "轻音乐", "助眠", "放松", "纯音乐", "白噪音", "钢琴曲"
        ]),
        QishuiGenre(id: "sad", name: "伤感", keywords: [
            "伤感", "失恋", "emo", "伤感情歌", "扎心", "深夜"
        ])
    ]

    /// 取第 round 批关键词（窗口滚动，保证每批结果不同）
    static func keywordWindow(for genre: QishuiGenre, round: Int) -> [String] {
        let pool = genre.keywords
        guard !pool.isEmpty else { return [] }
        let count = min(keywordsPerBatch, pool.count)
        let start = ((round * count) % pool.count + pool.count) % pool.count
        return (0..<count).map { pool[(start + $0) % pool.count] }
    }

    static let defaultGenre = genres[0]
}
