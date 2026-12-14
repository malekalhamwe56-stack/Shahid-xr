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
        Feature(1, "AI Color Correction Pro", "تصحيح الألوان", .built, "Curves, colour wheels, six hue bands, .cube LUT import and automatic colour from on-device scene analysis.", "منحنيات وعجلات ألوان وست نطاقات لونية واستيراد LUT وتصحيح تلقائي من تحليل المشهد على الجهاز."),
        Feature(2, "Smart HDR Enhancement", "تحسين HDR", .partial, "HDR videos are detected and processed at 10 bits, but iOS hands them to apps as SDR, and the glasses show SDR.", "يُكتشف فيديو HDR ويُعالج بدقة 10 بت، لكن iOS يسلّمه للتطبيقات كـ SDR والنظارة تعرض SDR."),
        Feature(3, "AI 4K Upscaling", "رفع الدقة إلى 4K", .built, "Apple's VideoToolbox super resolution: live for small videos, best model in the processing queue. Needs a recent iPhone.", "رفع الدقة من VideoToolbox: مباشر للفيديوهات الصغيرة وبأقوى نموذج في طابور المعالجة. يحتاج آيفون حديثاً."),
        Feature(4, "Ultra Sharp AI", "زيادة الحدة", .built, "GPU sharpening that limits halos, texture boost and extra detail on detected faces.", "حدة على المعالج الرسومي تمنع الهالات، مع إبراز الملمس وتفاصيل الوجوه المكتشفة."),
        Feature(5, "AI Noise Reduction", "تقليل التشويش", .built, "VideoToolbox temporal noise filter plus spatial and colour-noise cleanup on the GPU.", "مرشح التشويش الزمني من VideoToolbox مع تنظيف مكاني ولوني على المعالج الرسومي."),
        Feature(6, "AI Video Restoration", "ترميم الفيديو", .built, "Block, banding and scratch cleanup, temporal noise and upscaling, live or as a saved copy. No colourising.", "إزالة التكتل والتدرجات والخدوش مع التشويش الزمني ورفع الدقة، مباشرة أو كنسخة محفوظة. دون تلوين."),
        Feature(7, "Motion AI 120Hz", "تحسين الحركة 120 هرتز", .built, "VideoToolbox frame interpolation doubles the frame rate where the iPhone supports it.", "توليد الإطارات من VideoToolbox يضاعف معدل الإطارات حيث يدعمه الآيفون."),
        Feature(8, "OLED Black Optimizer", "تحسين الأسود", .built, "Black level, shadows, gamma and highlight protection.", "مستوى الأسود والظلال وجاما وحماية المناطق الفاتحة."),
        Feature(9, "Cinema Infinity", "السينما الافتراضية", .built, "Screen size, distance, height and curve in a virtual room, plus a flat mode.", "حجم الشاشة والمسافة والارتفاع والتقوس داخل صالة افتراضية، مع وضع مسطح."),
        Feature(10, "Infinite Multi-Screen", "شاشات متعددة", .built, "Several web, PDF, notes and video panels on the glasses. iOS gives one external screen, so the panels share it.", "عدة نوافذ ويب وPDF وملاحظات وفيديو على النظارة. يعطي iOS شاشة خارجية واحدة فتتقاسمها النوافذ."),
        Feature(11, "AI 2D-to-3D Pro", "تحويل 2D إلى 3D", .built, "Depth Anything V2 on the Neural Engine makes side-by-side 3D. Switch the glasses to 3D mode; the phone shows red/cyan.", "نموذج Depth Anything V2 على المحرك العصبي يصنع 3D جنباً إلى جنب. فعّل وضع 3D في النظارة؛ الهاتف يعرض أحمر/سماوي."),
        Feature(12, "VR Cinema 360", "سينما 360", .built, "360 and 180 videos and 3D side-by-side/top-bottom. Look around with a finger, AirPods or the iPhone.", "فيديو 360 و180 و3D جنباً إلى جنب وفوق/تحت. انظر حولك بالإصبع أو AirPods أو الآيفون."),
        Feature(13, "Scene Intelligence", "تحليل المشاهد", .built, "On-device analysis of brightness, colour, motion, faces and scene type.", "تحليل على الجهاز للسطوع واللون والحركة والوجوه ونوع المشهد."),
        Feature(14, "AI Auto Director", "المخرج التلقائي", .built, "Adjusts exposure, colour and detail per scene, smoothly.", "يضبط التعريض واللون والتفاصيل لكل مشهد بنعومة."),
        Feature(15, "Cinematic Profiles", "ملفات السينما", .built, "Cinema, film and style presets, your own presets, LUTs and picture settings export/import.", "إعدادات سينما وأفلام وأنماط، وإعداداتك الخاصة، وملفات LUT، وتصدير واستيراد إعدادات الصورة."),
        Feature(16, "Gaming Vision", "وضع الألعاب", .built, "Lowest-delay processing and brighter shadows for content shown by this app.", "معالجة بأقل تأخير وظلال أوضح لما يعرضه هذا التطبيق."),
        Feature(17, "UltraWide Cinema", "السينما العريضة", .built, "16:9, 21:9 and 32:9 framing on a flat or curved screen.", "إطارات 16:9 و21:9 و32:9 على شاشة مسطحة أو منحنية."),
        Feature(18, "Eye Comfort AI", "راحة العين", .built, "Warm and night presets and break reminders.", "إعدادات دافئة وليلية وتذكير بالاستراحة."),
        Feature(19, "Smart Head Tracking", "تتبع الرأس", .partial, "VITURE gives no iOS access to the glasses' sensors. AirPods or iPhone motion are used instead; the glasses' own 3DoF still works.", "لا تتيح VITURE لنظام iOS حساسات النظارة. تُستخدم حركة AirPods أو الآيفون بدلاً منها، وتتبع النظارة المدمج يعمل."),
        Feature(20, "AI Live Subtitles", "ترجمة حية", .built, "Speech-to-text on the iPhone, then on-device translation. Languages depend on what iOS has downloaded.", "تحويل الكلام إلى نص على الآيفون ثم ترجمة على الجهاز. اللغات حسب ما نزّله iOS."),
        Feature(21, "Spatial Audio Engine", "الصوت المكاني", .built, "Equaliser, dialogue boost, night mode and iOS head-tracked spatial audio on supported AirPods.", "معادل صوت وتوضيح الحوار ووضع ليلي وصوت مكاني من iOS مع AirPods الداعمة."),
        Feature(22, "Compression Fix AI", "إصلاح آثار الضغط", .built, "Removes blocks and banding from compressed video on the GPU.", "يزيل التكتل والتدرجات من الفيديو المضغوط على المعالج الرسومي."),
        Feature(23, "XR Display Calibration", "معايرة الشاشة", .built, "Test patterns, colour fringe and edge alignment, display report.", "أنماط اختبار ومحاذاة هالات الألوان والأطراف وتقرير الشاشة."),
        Feature(24, "Live A/B Comparison", "مقارنة قبل/بعد", .built, "Split screen and hold for the original.", "شاشة مقسومة وعرض الأصل بالضغط المطول."),
        Feature(25, "Cloud AI Super Engine", "المعالجة السحابية", .built, "Runs on the iPhone instead of a server: the processing queue saves upscaled, smoothed, cleaned and steadied copies.", "تعمل على الآيفون بدل الخادم: طابور المعالجة يحفظ نسخاً مرفوعة الدقة ومنعّمة ونظيفة ومثبّتة."),
        Feature(26, "AI Personal Presets", "إعدادات شخصية", .partial, "Your presets, and each video remembers its own settings and screen. It does not learn your taste.", "إعداداتك، وكل فيديو يتذكر إعداداته وشاشته. لا يتعلم ذوقك."),
        Feature(27, "Smart Gesture Controller", "التحكم بالإيماءات", .built, "Hand gestures through the front camera, game controllers, keyboards and AirPods buttons.", "إيماءات اليد عبر الكاميرا الأمامية ويد التحكم ولوحة المفاتيح وأزرار AirPods."),
        Feature(28, "AI Movie Experience", "تجربة الأفلام الذكية", .built, "Automatic picture, room lighting, subtitles, film companion and voice commands together.", "صورة تلقائية وإضاءة الصالة والترجمة ومرافق الفيلم والأوامر الصوتية معاً."),
        Feature(29, "Nebula Streaming Hub", "مركز البث", .built, "Browser, tabs, bookmarks, history, workspaces and glasses screen. Netflix, Disney+ and Prime open best in their own apps; their picture cannot be processed.", "متصفح وتبويبات ومفضلة وسجل ومساحات عمل وعرض على النظارة. نتفليكس وديزني+ وبرايم أفضل في تطبيقاتها، ولا يمكن معالجة صورتها."),
        Feature(30, "AI Cinema Director", "مخرج السينما الذكي", .built, "Scene-aware picture and room lighting that follow the film.", "صورة وإضاءة صالة تتبع المشهد."),
        Feature(31, "Virtual IMAX Theater", "صالة سينما ضخمة", .built, "A large curved screen in a lit virtual room.", "شاشة كبيرة منحنية في صالة افتراضية مضاءة."),
        Feature(32, "AI Ambient Cinema", "إضاءة محيطة", .built, "Room light and glow follow the video's colours, with optional ambient sound.", "إضاءة الصالة والوهج تتبع ألوان الفيديو، مع صوت محيطي اختياري."),
        Feature(33, "AI Movie Companion", "مرافق الأفلام", .built, "Film facts from Wikipedia on request; recaps and answers from the subtitles need Apple Intelligence.", "معلومات الفيلم من ويكيبيديا عند الطلب؛ التلخيص والأجوبة من الترجمة تحتاج Apple Intelligence."),
        Feature(34, "AI Voice Dubbing", "الدبلجة", .partial, "Reads translated subtitles with iOS voices. It cannot copy the actors' voices.", "يقرأ الترجمة بأصوات iOS، ولا يستطيع تقليد أصوات الممثلين."),
        Feature(35, "Optical Vision Correction", "التصحيح البصري", .partial, "Colour fringe, edge distortion and scale alignment. Eyesight correction needs lenses.", "محاذاة هالات الألوان وتشوه الأطراف والمقياس. تصحيح النظر يحتاج عدسات."),
        Feature(36, "AI Local Contrast Pro", "التباين الموضعي", .built, "Local contrast and shadow lift on the GPU.", "تباين موضعي ورفع الظلال على المعالج الرسومي."),
        Feature(37, "AI Face Detail Recovery", "تحسين الوجوه", .built, "Vision finds faces and the GPU adds detail only there.", "يكتشف Vision الوجوه ويضيف المعالج الرسومي التفاصيل فيها فقط."),
        Feature(38, "Film Look Generator", "مظهر الأفلام", .built, "Film grain, vignette and film presets.", "حبيبات الفيلم والتظليل وإعدادات الأفلام."),
        Feature(39, "AI Video Stabilizer", "تثبيت الفيديو", .built, "Live stabilising with Vision, and a smoother two-pass version in the processing queue.", "تثبيت مباشر بـ Vision، ونسخة أنعم على مرحلتين في طابور المعالجة."),
        Feature(40, "Gaming Arena 360", "ساحة الألعاب", .partial, "Cloud gaming sites on the big screen or in the virtual room. Games are not rendered in 360.", "مواقع الألعاب السحابية على الشاشة الكبيرة أو في الصالة. الألعاب لا تُعرض بـ 360."),
        Feature(41, "AI Gaming Optimizer", "محسن الألعاب", .partial, "Advice from what iOS reports. It cannot change other apps or the glasses' settings.", "نصائح مما يعلنه iOS، ولا يستطيع تغيير التطبيقات الأخرى أو إعدادات النظارة."),
        Feature(42, "Spatial Gaming HUD", "واجهة اللعب", .built, "Clock, battery, network, frame rate and heat overlay on the glasses.", "شريط الساعة والبطارية والشبكة والإطارات والحرارة على النظارة."),
        Feature(43, "Virtual Workspace 360", "مساحة العمل", .partial, "Templates of web, PDF and notes panels on the glasses. Panels are flat, not placed around you.", "قوالب نوافذ ويب وPDF وملاحظات على النظارة. النوافذ مسطحة وليست حولك."),
        Feature(44, "Nebula AI Assistant", "المساعد الذكي", .built, "Arabic and English voice or text commands work offline; open questions need Apple Intelligence.", "أوامر بالصوت أو الكتابة بالعربية والإنجليزية دون إنترنت؛ الأسئلة المفتوحة تحتاج Apple Intelligence."),
        Feature(45, "Universal Live Translator", "المترجم الفوري", .built, "Listens and translates on the iPhone, and can speak the translation.", "يستمع ويترجم على الآيفون ويمكنه نطق الترجمة."),
        Feature(46, "AI Visual Memory", "الذاكرة البصرية", .built, "Saved moments and notes with search by words and day.", "لقطات وملاحظات محفوظة مع بحث بالكلمات واليوم."),
        Feature(47, "GPU Auto Scaling", "توسيع الخوادم", .built, "On the iPhone instead of servers: work is lowered automatically by heat, battery and memory.", "على الآيفون بدل الخوادم: تُخفف المعالجة تلقائياً حسب الحرارة والبطارية والذاكرة."),
        Feature(48, "Social Cinema Universe", "السينما الاجتماعية", .partial, "SharePlay over FaceTime with chat. Everyone needs the same video file.", "SharePlay عبر FaceTime مع محادثة. يحتاج الجميع ملف الفيديو نفسه."),
        Feature(49, "AI Dream Environments", "بيئات افتراضية", .built, "Built-in rooms, rooms from a description, and Image Playground backdrops.", "صالات جاهزة وصالات من وصف وخلفيات من Image Playground.")
    ]
}
