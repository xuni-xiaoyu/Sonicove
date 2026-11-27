import SwiftUI

// MARK: - 版本更新日志（设置页与首次更新弹窗使用）

struct VersionLog: Identifiable {
    let id: String
    let version: String
    let title: String
    let notices: [String]
    let features: [String]
    let fixes: [String]
    let imageURL: URL?
    let textColorHex: String?

    init(id: String, version: String, title: String, notices: [String] = [], features: [String], fixes: [String], imageURL: URL? = nil, textColorHex: String? = nil) {
        self.id = id
        self.version = version
        self.title = title
        self.notices = notices
        self.features = features
        self.fixes = fixes
        self.imageURL = imageURL
        self.textColorHex = textColorHex
    }
}

enum ChangelogStore {
    static let lastSeenKey = "sonicove.lastSeenVersion"

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    static var lastSeenVersion: String {
        UserDefaults.standard.string(forKey: lastSeenKey) ?? ""
    }

    static func markSeen() {
        UserDefaults.standard.set(currentVersion, forKey: lastSeenKey)
        UserDefaults.standard.synchronize()
    }

    static var shouldShowWhatsNew: Bool {
        lastSeenVersion != currentVersion
    }

    static var latest: VersionLog? { logs.first }

    /// 更新日志从 GitHub Releases 读取；网络不可用时继续显示内置历史记录。
    static func fetchRemoteLatest() async -> VersionLog? {
        guard let remote = try? await UpdateChecker.fetchLatest() else { return nil }
        return versionLog(from: remote)
    }

    static func fetchRemoteHistory() async -> [VersionLog] {
        guard let remoteLogs = try? await UpdateChecker.fetchHistory() else { return [] }
        return remoteLogs.map { versionLog(from: $0) }
    }

    private static func versionLog(from remote: UpdateChecker.ReleaseInfo) -> VersionLog {
        let notes = remote.body
            .split(whereSeparator: { $0 == "\n" || $0 == "\r" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return VersionLog(
            id: "server-\(remote.version)",
            version: remote.version,
            title: remote.name,
            features: notes,
            fixes: [],
            imageURL: remote.notesImageURL,
            textColorHex: remote.notesTextColorHex
        )
    }

    static let logs: [VersionLog] = [
        VersionLog(
            id: "1.7.54",
            version: "1.7.54",
            title: "汽水音乐并入搜索页",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "汽水音乐成为搜索页的第 6 个平台 tab，与网易云 / QQ / 酷狗 / 酷我 / 咪咕 并列",
                "汽水改走原生接口：搜索免签名直连，直链取最高 251kbps 档",
                "移除首页的汽水独立主页，移除自定义音源里的汽水 LX 源预设",
                "内置「非常刀」音源保留，覆盖其余五个平台"
            ],
            fixes: [
                "第三方脚本的汽水直链缺少 device_platform 参数导致无法播放"
            ]
        ),
        VersionLog(
            id: "1.7.53",
            version: "1.7.53",
            title: "汽水主页改版：分类与推荐流",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "汽水主页新增 12 个分类胶囊：热歌 / 新歌 / 流行 / 说唱 / 电音 / 国风 / 粤语 / 怀旧 / 民谣 / 摇滚 / 治愈 / 伤感",
                "每个分类自动拼出推荐流，并发搜多组关键词合并去重，通常 70～90 首",
                "「换一批」切换关键词窗口，每次结果都不一样",
                "导入卡片下沉，搜索与推荐流排前面"
            ],
            fixes: []
        ),
        VersionLog(
            id: "1.7.52",
            version: "1.7.52",
            title: "汽水曲库真搜索",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "汽水主页新增「搜索汽水曲库」，直接搜汽水原始曲目并播放",
                "播放与下载支持第三方平台专属曲目，跳过官方查询直接由音源解析",
                "第三方曲目不再与同 id 的网易云歌曲混为一首"
            ],
            fixes: []
        ),
        VersionLog(
            id: "1.7.51",
            version: "1.7.51",
            title: "内置音源：非常刀（含汽水）",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "内置「非常刀」聚合音源，首次启动自动装进自定义音源并启用",
                "覆盖网易云 / QQ / 酷狗 / 酷我 / 咪咕 / 汽水音乐，汽水走官方免费直链",
                "自定义音源页新增一键启用卡片，删掉后可点回来装回",
                "汽水主页能识别声明了 qs 平台的音源"
            ],
            fixes: []
        ),
        VersionLog(
            id: "1.7.50",
            version: "1.7.50",
            title: "汽水音乐独立主页",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "首页平台切换新增「汽水音乐」，选中后进入专属主页",
                "粘贴汽水分享链接自动认出歌名 / 歌手，存入「我的汽水」",
                "「我的汽水」支持「找同名」：按歌名在站内搜索并直接播放",
                "主页自动检测汽水音乐音源状态，未导入时一键跳转导入"
            ],
            fixes: []
        ),
        VersionLog(
            id: "1.7.49",
            version: "1.7.49",
            title: "预置音源：汽水音乐一键导入",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "自定义音源页新增「预置音源」：汽水音乐一键导入（复制 LX 源地址后点一下即可，自动补名字）",
                "剪贴板里是 JSON 也能直接导入"
            ],
            fixes: []
        ),
        VersionLog(
            id: "1.7.48",
            version: "1.7.48",
            title: "歌手主页改版与刷新轮换",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "歌手主页按参考图改版：大圆头像 + 名字 + 首数/专辑数、红色「播放热门」、心形收藏歌手、返回下方保留搜索框",
                "热门单曲改为「N 首歌曲 + 批量下载」列表（封面 / 歌名 / VIP / 歌手 / 时长）",
                "酷我 / 咪咕排行榜扩充到最多 10 个入口"
            ],
            fixes: [
                "修复推荐页刷新后推荐歌曲没有变化",
                "修复发现页 QQ / 酷狗 / 酷我 / 咪咕 刷新无效：改为按轮次轮换搜索关键词"
            ]
        ),
        VersionLog(
            id: "1.7.47",
            version: "1.7.47",
            title: "同步入口、交流群与稳定性修复",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "歌单页右上角新增「同步平台歌单」按钮（导入左侧）",
                "「我的」最近播放上方新增「交流群」，可打开 Telegram 群 t.me/Sonicove8 或复制链接",
                "强制 120Hz 现在可以真正关闭，并会记住你的选择",
                "更新检查的发布页链接也走 GitHub 加速"
            ],
            fixes: [
                "修复批量下载点了没反应（任务状态残留导致按钮失效）",
                "修复新系统（iOS 26/27）上音频会话配置失败导致无法播放：增加多级兜底"
            ]
        ),
        VersionLog(
            id: "1.7.46",
            version: "1.7.46",
            title: "刷新入口兜底",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "发现页标题右侧新增刷新圆钮，列表顶部也有「下拉刷新 · 点这里也可以」入口",
                "推荐页刷新圆钮改为始终显示",
                "刷新完成会提示「已刷新」"
            ],
            fixes: [
                "下拉手势在某些页面上不触发时，仍可用按钮刷新"
            ]
        ),
        VersionLog(
            id: "1.7.45",
            version: "1.7.45",
            title: "自绘下拉刷新",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "推荐页 / 发现页改用自绘下拉刷新：下拉时出现圆形指示器，拉过阈值松手即刷新"
            ],
            fixes: [
                "修复系统下拉刷新在自定义容器里不触发、下拉没有反应"
            ]
        ),
        VersionLog(
            id: "1.7.44",
            version: "1.7.44",
            title: "刷新真实拉新与导入歌单信息",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "导入歌单会带上平台（网易云音乐）、歌单封面、歌单名与创建者，列表与详情页都能看到",
                "下拉刷新每次取下一批歌单，不再反复显示同样的内容"
            ],
            fixes: [
                "修复推荐 / 发现刷新后不换内容",
                "修复发现页刷新后 30 首热门歌曲消失",
                "修复刷新状态卡住导致后续下拉无反应"
            ]
        ),
        VersionLog(
            id: "1.7.43",
            version: "1.7.43",
            title: "导入识别增强",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "导入歌单支持网易云短链（163cn.tv）与分享文案里夹带的链接"
            ],
            fixes: [
                "修复粘贴歌单后提示「无法识别歌单格式」"
            ]
        ),
        VersionLog(
            id: "1.7.42",
            version: "1.7.42",
            title: "刷新稳定性与导入修复",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "导入歌单新增一键「粘贴」按钮，直接读取剪贴板内容"
            ],
            fixes: [
                "修复推荐 / 发现下拉刷新后显示「已取消」、需要重试的问题",
                "修复下拉刷新时内容清空、骨架屏闪动导致的卡顿",
                "修复导入歌单点了开始导入没有反应"
            ]
        ),
        VersionLog(
            id: "1.7.41",
            version: "1.7.41",
            title: "导入歌单输入框修复",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [],
            fixes: [
                "修复导入歌单「粘贴歌单」输入框：占位提示错位、输入区域背景露白、光标与文字位置不一致"
            ]
        ),
        VersionLog(
            id: "1.7.40",
            version: "1.7.40",
            title: "下拉刷新与发现页稳定性",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "推荐页支持从顶部下拉刷新",
                "发现页下拉刷新改为清空后重新拉取新内容"
            ],
            fixes: [
                "修复发现页网易云反复刷新、内容跳动：去掉自动分页加载，返回页面不再重复请求",
                "修复分类加载触发二次请求"
            ]
        ),
        VersionLog(
            id: "1.7.39",
            version: "1.7.39",
            title: "导入歌单页重做与发现页下拉刷新",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "导入歌单页按参考图重做：粘贴歌单大输入框、选择 JSON/文本文件、开始导入、说明卡片",
                "发现页支持从上到下滑动刷新（歌单与热门歌曲一起重拉，刷新时保留旧内容）",
                "「我的」底部补上「支持项目」卡片",
                "去掉名片右侧频谱的说明文字"
            ],
            fixes: [
                "修复 QQ / 酷狗登录弹窗高度不一致、位置不对的问题"
            ]
        ),
        VersionLog(
            id: "1.7.38",
            version: "1.7.38",
            title: "设置新增储存与性能、支持项目与耳机暂停",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "设置新增「储存与下载」：缓存占用统计、一键清除缓存、下载音质、下载时保存歌词",
                "设置新增「显示与性能」（均衡器上方）：强制 120Hz 开关真正生效",
                "设置新增「拔出耳机自动暂停」：断开耳机 / 蓝牙 / 车载时自动暂停",
                "「我的」底部新增「支持项目」，可打开赞助页面跳转爱发电",
                "发现页分类去重，「全部」只出现一次；歌单卡片直接全部显示",
                "本地歌单移除「一键同步歌单」与「排序」"
            ],
            fixes: [
                "修复我的页名片左侧频谱点击会打开视频预览，改为点击直接上传/更换卡片（长按可删除）",
                "修复网易云首页反复出现加载态：每日推荐失败时回落到热门歌曲并始终使用缓存"
            ]
        ),
        VersionLog(
            id: "1.7.37",
            version: "1.7.37",
            title: "酷我咪咕榜单与发现页改版",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "发现页改版：平台圆钮 + 精选 + 分类胶囊 + 横向「官方推荐歌单」卡片 + 底部「XX 热门歌曲」列表与批量下载",
                "发现页平台切换改为玻璃浮层（图标 + 名称 + 勾选），不再是系统弹窗",
                "酷我 / 咪咕主页新增排行榜（热歌榜 / 飙升榜 / 新歌榜 / 华语榜）"
            ],
            fixes: [
                "修复酷我 / 咪咕「每日推荐」刷新提示没有返回新内容",
                "修复酷我 / 咪咕没有官方排行榜"
            ]
        ),
        VersionLog(
            id: "1.7.36",
            version: "1.7.36",
            title: "歌单封面按封面主色渐隐（Apple Music 效果）",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "歌单 / 榜单详情：顶部大封面按宽度铺满，下沿长渐变融进封面主色底，整页像 Apple Music 一样沉浸",
                "返回、搜索圆钮用半透明胶囊压在封面上"
            ],
            fixes: []
        ),
        VersionLog(
            id: "1.7.35",
            version: "1.7.35",
            title: "歌单封面铺满顶部（Apple Music 风格）",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "歌单 / 榜单详情封面改为按宽度铺满顶部（近方形大图），下沿渐隐到模糊底，与 Apple Music 一致"
            ],
            fixes: []
        ),
        VersionLog(
            id: "1.7.34",
            version: "1.7.34",
            title: "歌单页对齐最新参考图",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "歌单 / 榜单详情：顶部清晰封面 + 封面模糊铺满整页做底，白色标题压在渐隐上",
                "三个圆钮改为参考图样式：左书签收藏、中白色胶囊「播放」、右随机播放",
                "右上角搜索圆钮，点开才出现歌单内搜索框",
                "「批量下载」改为红色胶囊，位于首数右侧"
            ],
            fixes: []
        ),
        VersionLog(
            id: "1.7.33",
            version: "1.7.33",
            title: "歌单页封面模糊底与三圆钮",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "歌单 / 榜单详情改为封面模糊铺满整页，壁纸不再从内容区透出来",
                "三个圆钮对齐参考图：左→顺序播放、中白色胶囊播放、右↓下载",
                "简介「更多 / 收起」移到右下角"
            ],
            fixes: []
        ),
        VersionLog(
            id: "1.7.32",
            version: "1.7.32",
            title: "真正的沉浸式歌单页",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "歌单 / 榜单详情彻底隐藏系统导航栏，封面从屏幕最顶端铺满，标题压在封面渐隐上",
                "返回圆钮浮在封面左上角，不占一行高度",
                "平台歌单、本地歌单、网易云 / QQ / 酷狗榜单全部共用同一套沉浸式页面"
            ],
            fixes: []
        ),
        VersionLog(
            id: "1.7.31",
            version: "1.7.31",
            title: "榜单页统一沉浸式、发现页顶格、队列拖动修复",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "网易云 / QQ / 酷狗 排行榜详情统一改成沉浸式大封面页（大封面 + 居中标题 + 随机/播放/收藏三圆钮 + 搜索与收藏 + 批量下载）",
                "发现页顶栏升到顶部，标题与平台圆钮紧贴状态栏"
            ],
            fixes: [
                "修复播放队列拖动失效：三横杠拖动改为高优先级手势，不再被列表滚动吃掉"
            ]
        ),
        VersionLog(
            id: "1.7.30",
            version: "1.7.30",
            title: "修复酷我与咪咕歌单",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "酷我音乐、咪咕音乐的歌单页补上常用分类（华语 / 流行 / 摇滚 / 民谣 / 电子 / 古典 / 英文）"
            ],
            fixes: [
                "修复酷我歌单广场一直显示「暂时没有内容」：歌单 ID 是字符串，原先被过滤掉了",
                "修复咪咕歌单广场为空：接口返回里包着总数与纠正词，原先被当成歌单解析",
                "修复酷我歌单曲目时长、ID 解析不兼容新版字段",
                "修复咪咕歌单曲目歌手丢失"
            ]
        ),
        VersionLog(
            id: "1.7.29",
            version: "1.7.29",
            title: "歌单详情对齐沉浸式风格、发现页清理",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "歌单详情对齐参考视频：沉浸式大封面、浅色居中标题、随机 / 播放 / 加号三个圆钮、搜索 + 收藏星标工具条",
                "收藏改为「加号」圆钮或列表右上星标，选中后打勾",
                "发现页：去掉顶部系统搜索与多余返回键，只保留平台圆钮 + 精选大标题 + 分类胶囊 + 官方推荐歌单",
                "本地歌单详情同步改为同一套三圆钮 + 搜索图标布局"
            ],
            fixes: [
                "修复发现页出现两个返回按钮",
                "修复发现页顶部多余的搜索栏"
            ]
        ),
        VersionLog(
            id: "1.7.28",
            version: "1.7.28",
            title: "统一歌单详情、发现页改版与我的收藏",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "所有能打开的歌单（推荐 / 发现 / 歌单 / 榜单）统一成同一套详情页：大封面 + 歌名 + 上传者 + 首数 + 收藏/播放/随机三个小按钮 + 简介 + 批量下载",
                "歌单详情的三个小按钮居中放置，播放改为白色宽胶囊",
                "发现页改版：左上角平台圆钮 + 大标题「精选」+ 分类胶囊 + 「官方推荐歌单」横向大卡（封面带播放量角标）+ 歌单名 + 作者",
                "「我的」页新增「收藏的歌单与专辑」入口，放在最近播放与下载管理之间，三者同一张卡片无间距",
                "新增「我的收藏」页面：专辑 / 歌手 / 收藏三段切换，空态为心形图标 + 还没有收藏内容",
                "播放队列拖动降低灵敏度，需要拖过半行多才换位"
            ],
            fixes: []
        ),
        VersionLog(
            id: "1.7.27",
            version: "1.7.27",
            title: "队列手柄拖动、歌单详情改版与单键深浅色",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "播放队列改为按住右侧三横杠拖动换位，滑动曲目仍可正常滚动",
                "歌单打开页改版：大封面标题区 + 白色「全部播放」胶囊 + 随机按钮 + 简介 + 搜索 + 红色「批量下载」",
                "「我的」页深浅色改为一个圆钮：太阳切换浅色、月亮切换深色，点一下来回切换"
            ],
            fixes: []
        ),
        VersionLog(
            id: "1.7.26",
            version: "1.7.26",
            title: "队列直接拖动、我的页合并卡片与歌单详情",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "播放队列按住整行即可直接拖动排序，去掉「排序 / 完成」按钮",
                "队列页与播放器内的继续播放列表统一，修复队列页无法下拉的问题",
                "「我的」页把最近播放与下载管理合并进同一张卡片，中间只有分割线",
                "入口图标改为彩色圆形图标（红心 / 橙色时钟 / 蓝色下载）",
                "本地歌单详情页改版：封面 + 歌名 + 首数，白色「全部播放」胶囊 + 随机按钮 + 红色「批量下载」"
            ],
            fixes: [
                "修复播放队列页面无法下拉"
            ]
        ),
        VersionLog(
            id: "1.7.25",
            version: "1.7.25",
            title: "本地歌单页纯净版",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "歌单页只留本地歌单：移除平台歌单（我的歌单 / 我的 QQ 歌单 / 我的酷狗歌单）与收藏歌单",
                "歌单页左上角的平台切换圆钮去掉，改为居中标题「本地歌单」+ 右上角导入 / 新建两颗圆钮",
                "「最近播放」从歌单页折叠进「我的」页，位置在下载管理上方"
            ],
            fixes: []
        ),
        VersionLog(
            id: "1.7.24",
            version: "1.7.24",
            title: "板块顺序与深浅色快捷钮",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "主页板块顺序调整：「官方排行榜」放到最上面，其后才是「推荐歌曲」",
                "「我的」页右上角改为两颗圆钮：太阳 = 浅色，月亮 = 深色，当前生效的那个高亮"
            ],
            fixes: []
        ),
        VersionLog(
            id: "1.7.23",
            version: "1.7.23",
            title: "主页改版、下载设置与本地歌单",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。"
            ],
            features: [
                "主页改版：大标题「推荐」+「官方排行榜」横滑封面卡 +「推荐歌曲」列表（序号 / 封面 / 歌手 / 时长），各平台主页统一",
                "推荐歌曲标题右侧新增「批量下载」，一键打开下载设置并默认全选",
                "下载面板改版为整页「下载设置」：音质整块卡片右侧打勾，底部固定「下载所选歌曲（n）」按钮",
                "歌单页改版：本地歌单置顶，新增「我喜欢的音乐」卡片、空态说明与「导入歌单」入口，右上角新增导入 / 新建圆钮",
                "底栏名称调整：主页改为「推荐」，精选改为「发现」"
            ],
            fixes: []
        ),
        VersionLog(
            id: "1.7.19",
            version: "1.7.19",
            title: "下载管理、队列排序与账号面板",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有，请支持正版。",
                "建议卸载后重新安装，避免覆盖安装带来的旧数据问题。"
            ],
            features: [
                "新增下载功能：歌单、榜单、每日推荐、专辑、歌手、本地歌单右侧都有下载入口",
                "下载面板可选音质（标准 / 较高 / 极高 / 无损 / Hi-Res / Master），可全选或点选歌曲后批量下载",
                "「我的」页新增「下载管理」：分「正在下载」「已下载」两页，逐曲显示下载状态",
                "下载管理支持添加本地文件、自定义下载位置、长按多选删除、左滑分享或删除、暂停 / 继续下载",
                "「账号音源与同步」固定显示：网易云 / QQ音乐 / 酷狗三行直接点按登录或退出",
                "设置里的「平台显示」并入账号面板，点按展开勾选",
                "主页左上角改为平台圆钮（与头像同尺寸），点击展开平台浮层",
                "播放队列支持拖动排序：点「排序」后直接拖动整行即可调整播放顺序",
                "歌单页移植为平台胶囊 + 大标题布局，支持下拉刷新并跟随主页平台",
                "我的头像卡片支持上传图片 / 视频作为卡片背景"
            ],
            fixes: [
                "修复播放队列拖动时两首歌重叠、行变黑的问题",
                "修复底栏隐藏不生效、点击设置闪退与设置页无法返回",
                "修复启动首帧闪烁与已缓存页面重新打开时的白屏",
                "修复歌单导入失败：网易云改用公开接口兜底，短链给出明确提示",
                "修复主页切换到酷我 / 咪咕后没有内容、平台圆钮不显示",
                "设置界面改为半屏拉起，可上拖展开"
            ]
        ),
        VersionLog(
            id: "1.7.13",
            version: "1.7.13",
            title: "平台切换、账号入口与播放队列排序",
            notices: [
                "本软件不提供音源，音乐版权归各平台所有。",
                "建议卸载后重新安装，避免覆盖安装带来的旧数据问题。"
            ],
            features: [
                "新增歌单链接导入本地歌单：支持网易云歌单链接、歌单 JSON 和「歌名 - 歌手」文本",
                "新增听歌时长云端同步，卸载重装后可恢复历史统计",
                "设置新增「运行环境信息」，可查看设备、系统版本、设备标识与界面尺寸",
                "新增液态容器颜色调节，可统一为所有玻璃容器着色",
                "新增隐藏右上角深浅切换按钮、隐藏自愿赞助入口两个开关",
                "新增酷我音乐、咪咕音乐两个平台，并从官网补全品牌图标",
                "专辑详情可跳转歌手主页，并新增「该歌手的其他专辑」",
                "歌手主页新增专辑区块",
                "「我的」头像卡片支持上传图片 / 视频作为卡片背景",
                "主页左上角新增平台圆钮，点击展开平台浮层菜单",
                "「我的」页新增账号登录入口",
                "播放队列支持拖动排序，可自由调整歌曲播放顺序"
            ],
            fixes: [
                "修复底栏隐藏不生效",
                "修复点击设置闪退、设置页无法返回",
                "修复启动首帧闪烁与已缓存页面重新打开时的白屏",
                "修复歌单导入失败：网易云改用公开接口兜底，短链给出明确提示",
                "修复主页切换到酷我 / 咪咕后没有内容",
                "修复平台胶囊不显示的问题",
                "设置界面改为半屏拉起，可上拖展开"
            ]
        ),
        VersionLog(
            id: "1.6.7",
            version: "1.6.7",
            title: "主页、播放器与缓存体验优化",
            notices: [
                "建议更新时卸载后重新安装，不要覆盖安装，否则可能出现部分问题。",
                "不是最新版请不要反馈问题，旧版本不再维护。",
                "本软件不提供下载服务，请支持官方网易云音乐、QQ 音乐和酷狗音乐平台。"
            ],
            features: [
                "新增“新碟上架”和“歌手”板块",
                "新增歌单搜索，并将歌单广场独立为单独页面",
                "“我的”入口移至右上角，支持自定义昵称和头像",
                "新增灵动岛与控制中心显示开关",
                "新增多项缓存机制，提升加载速度和使用体验",
                "优化底部栏动画，适配 Apple Music 风格的自动收缩效果",
                "Apple Music 风格主页新增磨砂背景",
                "账号入口移至设置页面",
                "修改默认强调色",
                "优化音源播放与切歌速度",
                "更新底部栏图标样式",
                "移除歌单液态容器"
            ],
            fixes: [
                "修复低版本系统无法调节进度条的问题",
                "修复歌词与音乐进度不同步的问题",
                "修复自定义排序后重新打开应用失效的问题"
            ]
        ),
        VersionLog(
            id: "1.6.6",
            version: "1.6.6",
            title: "歌单广场与播放体验优化",
            features: [
                "新增网易云和 QQ 音乐歌单广场搜索功能",
                "优化歌曲封面缓存",
                "优化歌词滑动后不返回当前播放位置的问题",
                "优化整体流畅性，低系统表现以实际测试为准",
                "优化网易云私人漫游问题，遇到问题可使用心动模式",
                "简化搜索界面，移除均衡器注释",
                "更换酷狗音乐歌单广场接口",
                "整体以优化和问题修复为主"
            ],
            fixes: [
                "修复 QQ 音乐本身有会员但无法播放的问题",
                "修复 iOS 26 以下系统无法返回的问题"
            ]
        ),
        VersionLog(
            id: "1.6.5.1",
            version: "1.6.5.1",
            title: "音源与歌单体验修复",
            features: [
                "修复歌单页播放器无法返回的问题",
                "删除内置音源功能和填写密钥（可从密钥后台复制链接导入）",
                "持续优化 QQ 音源问题",
                "增加歌单、主页和排行榜缓存，减少重复加载"
            ],
            fixes: [
                "软件不提供任何下载服务，不会导入音源的可在群里反馈"
            ]
        ),
        VersionLog(
            id: "1.6.5",
            version: "1.6.5",
            title: "音源播放修复",
            features: [
                "新增网易云免费音源"
            ],
            fixes: [
                "修复 QQ 音乐音源不能播放的问题",
                "修复自定义导入音源不能播放的问题"
            ]
        ),
    ]
}

// MARK: - 更新说明弹窗

struct WhatsNewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var remoteLog: VersionLog?

    var body: some View {
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: ThemeStore.shared.backgroundSyncAll ? ThemeStore.shared.customBackground : nil)
                ScrollView {
                    if let log = remoteLog ?? ChangelogStore.latest {
                        VersionLogCard(log: log)
                            .padding(16)
                    }
                }
                .sonicoveScrollIndicatorsHidden()
            }
            .navigationTitle("更新说明")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("开始使用") {
                        ChangelogStore.markSeen()
                        dismiss()
                    }
                    .font(SonicoveFont.appFont(14, .semibold))
                    .foregroundStyle(Color.sonicoveAmber)
                }
            }
        }
        .modifier(SonicoveSheetModifier(detents: [.medium, .large]))
        .task {
            remoteLog = await ChangelogStore.fetchRemoteLatest()
        }
        .onDisappear {
            ChangelogStore.markSeen()
        }
    }
}

struct ChangelogListView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var remoteLogs: [VersionLog] = []

    var body: some View {
        let remoteVersions = Set(remoteLogs.map(\.version))
        SonicoveNavigationStack {
            ZStack {
                GlassBackdrop(customColor: ThemeStore.shared.backgroundSyncAll ? ThemeStore.shared.customBackground : nil)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(remoteLogs) { log in
                            VersionLogCard(log: log)
                        }
                        ForEach(ChangelogStore.logs.filter { log in
                            !remoteVersions.contains(log.version)
                        }) { log in
                            VersionLogCard(log: log)
                        }
                    }
                    .padding(16)
                }
                .sonicoveScrollIndicatorsHidden()
            }
            .navigationTitle("更新日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .modifier(SonicoveSheetModifier(detents: [.medium, .large]))
        .task {
            remoteLogs = await ChangelogStore.fetchRemoteHistory()
        }
    }
}

private struct VersionLogCard: View {
    let log: VersionLog

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("v\(log.version)")
                    .font(SonicoveFont.appFont(16, .bold))
                    .foregroundStyle(Color.sonicoveAmber)
                Text(log.title)
                    .font(SonicoveFont.appFont(14, .semibold))
                    .foregroundStyle(textColor)
            }
            if let imageURL = log.imageURL {
                AsyncImage(url: imageURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    } else if phase.error != nil {
                        EmptyView()
                    } else {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 80)
                    }
                }
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            if !log.notices.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(log.notices, id: \.self) { notice in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.top, 1)
                            Text(notice)
                                .font(SonicoveFont.appFont(13, .semibold))
                                .foregroundStyle(.white)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(
                        colors: [Color.orange, Color.red.opacity(0.88)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
            }
            if !log.features.isEmpty {
                logSection(title: "新增功能", icon: "plus.circle.fill", items: log.features)
            }
            if !log.fixes.isEmpty {
                Divider().overlay(Color.sonicoveComment.opacity(0.15))
                logSection(title: "问题修复", icon: "checkmark.circle.fill", items: log.fixes)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            SonicoveGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .sonicoveCardShadow(radius: 9, y: 3)
    }

    private func logSection(title: String, icon: String, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LocalizedStringKey(title))
                .font(SonicoveFont.appFont(14, .bold))
                .foregroundStyle(Color.sonicoveAmber)
            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: icon)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.sonicoveAmber)
                        .padding(.top, 2)
                    Text(LocalizedStringKey(item))
                        .font(SonicoveFont.appFont(13))
                        .foregroundStyle(textColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var textColor: Color {
        if let raw = log.textColorHex, let color = Color(hex: raw) { return color }
        return Color.sonicoveLabel
    }
}
