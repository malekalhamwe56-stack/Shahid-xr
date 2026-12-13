/// The single source of truth for what is and isn't built.
/// "built" and "partial" mean the code exists; neither means it was tested on the glasses.
public struct Feature: Sendable, Identifiable {
    public enum Status: String, Sendable, CaseIterable {
        case built, partial, blocked, notStarted
    }

    public let id: Int
    public let english: String
    public let arabic: String
    public let status: Status
    public let noteEnglish: String
    public let noteArabic: String

    private init(_ id: Int, _ english: String, _ arabic: String, _ status: Status,
                 _ noteEnglish: String = "", _ noteArabic: String = "") {
        self.id = id
        self.english = english
        self.arabic = arabic
        self.status = status
        self.noteEnglish = noteEnglish
        self.noteArabic = noteArabic
    }

    public static let all: [Feature] = [
        Feature(1, "AI Color Correction Pro", "تصحيح الألوان", .partial, "Manual GPU controls and presets. No curves, HSL bands or grading wheels; nothing AI.", "تحكم يدوي على المعالج الرسومي وإعدادات جاهزة. دون منحنيات أو عجلات ألوان، ودون ذكاء اصطناعي."),
        Feature(2, "Smart HDR Enhancement", "تحسين HDR", .notStarted, "HDR video is converted to SDR by iOS before processing.", "يحوّل iOS فيديو HDR إلى SDR قبل المعالجة."),
        Feature(3, "AI 4K Upscaling", "رفع الدقة إلى 4K", .notStarted),
        Feature(4, "Ultra Sharp AI", "زيادة الحدة", .partial, "Halo-limited GPU sharpening, not AI.", "حدة على المعالج الرسومي تمنع الهالات، وليست ذكاءً اصطناعياً."),
        Feature(5, "AI Noise Reduction", "تقليل التشويش", .partial, "Spatial filter only. No temporal or AI denoising.", "مرشح مكاني فقط، دون معالجة زمنية أو ذكاء اصطناعي."),
        Feature(6, "AI Video Restoration", "ترميم الفيديو", .notStarted),
        Feature(7, "Motion AI 120Hz", "تحسين الحركة 120 هرتز", .notStarted),
        Feature(8, "OLED Black Optimizer", "تحسين الأسود", .partial, "Black level, shadow and gamma controls.", "تحكم بمستوى الأسود والظلال وجاما."),
        Feature(9, "Cinema Infinity", "السينما الافتراضية", .partial, "Size, position and aspect. No curvature or distance.", "الحجم والموضع ونسبة الأبعاد. دون تقوس أو مسافة."),
        Feature(10, "Infinite Multi-Screen", "شاشات متعددة", .partial, "One external screen; saved browser workspaces instead.", "شاشة خارجية واحدة، مع مساحات متصفح محفوظة بدلاً من الشاشات المتعددة."),
        Feature(11, "AI 2D-to-3D Pro", "تحويل 2D إلى 3D", .notStarted),
        Feature(12, "VR Cinema 360", "سينما 360", .partial, "Side-by-side and top/bottom 3D only. No 180 or 360.", "يدعم 3D جنباً إلى جنب وفوق/تحت فقط، دون 180 أو 360."),
        Feature(13, "Scene Intelligence", "تحليل المشاهد", .notStarted),
        Feature(14, "AI Auto Director", "المخرج التلقائي", .notStarted),
        Feature(15, "Cinematic Profiles", "ملفات السينما", .partial, "Built-in and custom presets. No import or export.", "إعدادات جاهزة ومخصصة، دون استيراد أو تصدير."),
        Feature(16, "Gaming Vision", "وضع الألعاب", .notStarted),
        Feature(17, "UltraWide Cinema", "السينما العريضة", .partial, "16:9, 21:9 and 32:9 framing. Real ultrawide depends on the glasses mode.", "إطارات 16:9 و21:9 و32:9. العرض العريض الحقيقي يعتمد على وضع النظارة."),
        Feature(18, "Eye Comfort AI", "راحة العين", .partial, "Warm and night presets. No reminders.", "إعدادات دافئة وليلية، دون تذكيرات."),
        Feature(19, "Smart Head Tracking", "تتبع الرأس", .blocked, "VITURE has no iOS SDK. The glasses' own 3DoF still works.", "لا توجد مكتبة VITURE لنظام iOS. تتبع النظارة المدمج يعمل وحده."),
        Feature(20, "AI Live Subtitles", "ترجمة حية", .notStarted),
        Feature(21, "Spatial Audio Engine", "الصوت المكاني", .notStarted),
        Feature(22, "Compression Fix AI", "إصلاح آثار الضغط", .notStarted),
        Feature(23, "XR Display Calibration", "معايرة الشاشة", .partial, "Test patterns, display report and software RGB alignment.", "أنماط اختبار وتقرير الشاشة ومحاذاة RGB برمجية."),
        Feature(24, "Live A/B Comparison", "مقارنة قبل/بعد", .partial, "Split screen and hold-for-original.", "شاشة مقسومة وعرض الأصل بالضغط المطول."),
        Feature(25, "Cloud AI Super Engine", "المعالجة السحابية", .notStarted, "Needs a GPU server.", "يحتاج خادماً بمعالج رسومي."),
        Feature(26, "AI Personal Presets", "إعدادات شخصية", .partial, "Saved presets and last settings. No learning.", "حفظ الإعدادات وآخر اختيار، دون تعلم."),
        Feature(27, "Smart Gesture Controller", "التحكم بالإيماءات", .partial, "iPhone remote and trackpad.", "الآيفون كريموت ولوحة لمس."),
        Feature(28, "AI Movie Experience", "تجربة الأفلام الذكية", .notStarted),
        Feature(29, "Nebula Streaming Hub", "مركز البث", .built, "Browser, tabs, bookmarks, history, workspaces and glasses screen. Netflix, Disney+ and Prime open best in their own apps.", "متصفح وتبويبات ومفضلة وسجل ومساحات عمل وعرض على النظارة. الأفضل فتح نتفليكس وديزني+ وبرايم في تطبيقاتها."),
        Feature(30, "AI Cinema Director", "مخرج السينما الذكي", .notStarted),
        Feature(31, "Virtual IMAX Theater", "صالة سينما ضخمة", .notStarted),
        Feature(32, "AI Ambient Cinema", "إضاءة محيطة", .notStarted),
        Feature(33, "AI Movie Companion", "مرافق الأفلام", .notStarted),
        Feature(34, "AI Voice Dubbing", "الدبلجة", .notStarted),
        Feature(35, "Optical Vision Correction", "التصحيح البصري", .partial, "Manual red/blue alignment with test patterns.", "محاذاة يدوية للأحمر والأزرق مع أنماط اختبار."),
        Feature(36, "AI Local Contrast Pro", "التباين الموضعي", .notStarted),
        Feature(37, "AI Face Detail Recovery", "تحسين الوجوه", .notStarted),
        Feature(38, "Film Look Generator", "مظهر الأفلام", .notStarted),
        Feature(39, "AI Video Stabilizer", "تثبيت الفيديو", .notStarted),
        Feature(40, "Gaming Arena 360", "ساحة الألعاب", .notStarted),
        Feature(41, "AI Gaming Optimizer", "محسن الألعاب", .notStarted),
        Feature(42, "Spatial Gaming HUD", "واجهة اللعب", .notStarted),
        Feature(43, "Virtual Workspace 360", "مساحة العمل", .partial, "Saved browser workspaces only.", "مساحات متصفح محفوظة فقط."),
        Feature(44, "Nebula AI Assistant", "المساعد الذكي", .notStarted),
        Feature(45, "Universal Live Translator", "المترجم الفوري", .notStarted),
        Feature(46, "AI Visual Memory", "الذاكرة البصرية", .notStarted),
        Feature(47, "GPU Auto Scaling", "توسيع الخوادم", .notStarted, "Needs a GPU server.", "يحتاج خادماً بمعالج رسومي."),
        Feature(48, "Social Cinema Universe", "السينما الاجتماعية", .notStarted, "Needs a server.", "يحتاج خادماً."),
        Feature(49, "AI Dream Environments", "بيئات افتراضية", .notStarted)
    ]
}
