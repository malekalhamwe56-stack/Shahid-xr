#!/usr/bin/env python3
"""Writes App/Localizable.xcstrings and checks that every interface literal has Arabic text."""
import json
import pathlib
import re

ARABIC = {
    "Home": "الرئيسية", "Streaming": "البث", "Cinema": "السينما", "Enhance": "التحسين", "Settings": "الإعدادات",
    "Glasses connected": "النظارة متصلة", "No external display": "لا توجد شاشة خارجية",
    "Connect the glasses with USB-C.": "وصّل النظارة بمنفذ USB-C.",
    "Mirroring the iPhone": "تعرض نسخة من شاشة الآيفون", "Showing your video": "تعرض الفيديو",
    "Showing a web page": "تعرض صفحة ويب", "Showing a test pattern": "تعرض نمط اختبار",
    "Continue watching": "متابعة المشاهدة", "Picture preset": "إعداد الصورة", "Performance": "الأداء",
    "Full quality": "الجودة الكاملة",
    "Reduced: the phone is warm or saving power": "مخفّضة: الهاتف دافئ أو في وضع توفير الطاقة",
    "Minimal: the phone is very hot": "الحد الأدنى: الهاتف ساخن جداً",
    "Search or enter address": "ابحث أو اكتب العنوان", "Reload": "إعادة التحميل", "Leave full screen": "الخروج من ملء الشاشة",
    "Back": "رجوع", "Forward": "التالي", "Tabs": "التبويبات", "Show on glasses": "العرض على النظارة",
    "Full screen": "ملء الشاشة", "Picture settings": "إعدادات الصورة", "More": "المزيد", "Add favorite": "إضافة إلى المفضلة",
    "Remove favorite": "إزالة من المفضلة", "Mobile site": "نسخة الجوال", "Desktop site": "نسخة سطح المكتب",
    "Start page": "صفحة البداية", "Favorites and history": "المفضلة والسجل", "Save workspace": "حفظ مساحة العمل",
    "Name": "الاسم", "Save": "حفظ", "Cancel": "إلغاء", "OK": "حسناً", "That app is not installed": "التطبيق غير مثبت",
    "Services": "الخدمات",
    "Netflix, Disney+ and Prime Video protect their video. Their own apps are the reliable way to watch; the glasses mirror the iPhone. Playback in this browser is not guaranteed.":
        "نتفليكس وديزني+ وبرايم فيديو تحمي محتواها. تطبيقاتها الرسمية هي الطريقة المضمونة للمشاهدة، والنظارة تعرض شاشة الآيفون. التشغيل داخل هذا المتصفح غير مضمون.",
    "Workspaces": "مساحات العمل", "Delete": "حذف", "Favorites": "المفضلة", "Recently visited": "زيارات حديثة",
    "App": "التطبيق", "Browser": "المتصفح", "New tab": "تبويب جديد", "Close": "إغلاق", "Done": "تم", "History": "السجل",
    "Showing on the glasses": "معروض على النظارة", "Back 10 seconds": "رجوع 10 ثوانٍ",
    "Play or pause": "تشغيل أو إيقاف", "Forward 10 seconds": "تقديم 10 ثوانٍ", "Scroll up": "تمرير للأعلى",
    "Scroll down": "تمرير للأسفل", "Fill screen with video": "ملء الشاشة بالفيديو",
    "Bring back to iPhone": "إرجاع إلى الآيفون", "Drag to move the pointer. Tap to click.": "اسحب لتحريك المؤشر، وانقر للضغط.",
    "The video could not be opened": "تعذّر فتح الفيديو",
    "This video is copy-protected and cannot be processed": "هذا الفيديو محمي ضد النسخ ولا يمكن معالجته",
    "Close video": "إغلاق الفيديو", "Glasses screen": "شاشة النظارة", "Screen size": "حجم الشاشة",
    "Horizontal position": "الموضع الأفقي", "Vertical position": "الموضع العمودي", "Aspect ratio": "نسبة الأبعاد",
    "Original": "الأصلي", "Crop to fill": "قص لملء الإطار", "3D video": "فيديو ثلاثي الأبعاد", "2D": "ثنائي الأبعاد",
    "Side by side": "جنباً إلى جنب", "Top and bottom": "فوق وتحت",
    "These settings show on the glasses.": "تظهر هذه الإعدادات على النظارة.", "Your videos": "فيديوهاتك",
    "Import from Files": "استيراد من الملفات", "Import from Photos": "استيراد من الصور",
    "No videos yet. Imported videos stay on this iPhone.": "لا توجد فيديوهات بعد. ما تستورده يبقى على هذا الآيفون.",
    "Save as preset": "حفظ كإعداد", "Light": "الإضاءة", "Color": "اللون", "Detail": "التفاصيل",
    "Applies to your imported videos. iOS does not let apps change the picture of streaming services.":
        "ينطبق على الفيديوهات التي تستوردها. لا يسمح iOS للتطبيقات بتعديل صورة خدمات البث.",
    "Exposure": "التعريض", "Brightness": "السطوع", "Contrast": "التباين", "Highlights": "المناطق الفاتحة",
    "Shadows": "الظلال", "Whites": "الأبيض", "Blacks": "الأسود", "Gamma": "جاما", "Saturation": "التشبع",
    "Vibrance": "الحيوية", "Temperature": "حرارة اللون", "Tint": "الصبغة", "Hue": "تدرج اللون",
    "Sharpness": "الحدة", "Noise reduction": "تقليل التشويش", "Reset picture": "إعادة ضبط الصورة", "Reset": "إعادة ضبط",
    "Color fringe alignment (pixels)": "محاذاة هالات الألوان (بالبكسل)",
    "Show test pattern on glasses": "عرض نمط اختبار على النظارة", "Stop pattern": "إيقاف النمط",
    "RGB align": "محاذاة RGB", "Grid": "شبكة", "Fine lines": "خطوط دقيقة", "Grey steps": "تدرج رمادي",
    "Red horizontal": "الأحمر أفقياً", "Red vertical": "الأحمر عمودياً", "Blue horizontal": "الأزرق أفقياً",
    "Blue vertical": "الأزرق عمودياً", "Compare": "مقارنة", "Enhanced": "المحسّن", "Split": "مقسوم",
    "Showing original": "يعرض الأصل", "Hold here to see the original": "اضغط مطولاً هنا لرؤية الأصل",
    "Language": "اللغة", "Change language": "تغيير اللغة", "Glasses": "النظارة", "Copied": "تم النسخ",
    "Copy diagnostics report": "نسخ تقرير التشخيص", "Privacy": "الخصوصية",
    "Your videos, history and settings stay on this iPhone. This version has no cloud service and uploads nothing.":
        "فيديوهاتك وسجلك وإعداداتك تبقى على هذا الآيفون. لا توجد خدمة سحابية في هذا الإصدار ولا يُرفع أي شيء.",
    "Clear browsing history": "مسح سجل التصفح", "Sign out of all sites": "تسجيل الخروج من كل المواقع",
    "Delete all cookies and website data?": "حذف كل ملفات الارتباط وبيانات المواقع؟",
    "Feature status": "حالة الميزات", "Version": "الإصدار",
    "Built and partial features have not all been tested on the glasses yet.":
        "الميزات المبنية والجزئية لم تُختبر كلها على النظارة بعد.",
    "Built": "مبنية", "Partial": "جزئية", "Blocked by iOS": "يمنعها iOS", "Not started": "لم تبدأ",
}

# Literals that are names, numbers or keys, not sentences to translate.
UNTRANSLATED = {"Shahid XR", "16:9", "21:9", "32:9", "?", "startTab", "openURL", "aiOn", "ar-SA", "en-US", "ShahidXR picture.json",
                "GeForce NOW", "Xbox Cloud Gaming", "Amazon Luna",
                # Assistant suggestions: the Arabic list sits next to the English one.
                "Open YouTube", "Start cinema mode", "Increase sharpness", "Gaming mode", "Enhance video"}


def without_paired_text(source):
    """Removes tr("English", "Arabic") calls and verbatim literals: they need no catalog entry."""
    pieces, position = [], 0
    for match in re.finditer(r"(?<![A-Za-z0-9_.])tr\(", source):
        if match.start() < position:
            continue
        depth, index, quoted = 1, match.end(), False
        while index < len(source) and depth:
            char = source[index]
            if char == "\\":
                index += 1
            elif char == '"':
                quoted = not quoted
            elif not quoted:
                depth += {"(": 1, ")": -1}.get(char, 0)
            index += 1
        pieces.append(source[position:match.start()])
        position = index
    pieces.append(source[position:])
    return re.sub(r'verbatim:\s*"(?:[^"\\\n]|\\.)*"', "verbatim: x", "".join(pieces))


root = pathlib.Path(__file__).resolve().parent.parent
found = set()
for path in (root / "App").rglob("*.swift"):
    if path.parent.name not in ("UI", "Engine"):
        continue
    for text in re.findall(r'"((?:[^"\\\n]|\\.)*)"', without_paired_text(path.read_text())):
        interface = path.parent.name == "UI"
        if not text or "\\" in text or "%" in text or text.startswith("CF") or text in UNTRANSLATED:
            continue
        if "://" in text or not re.search(r"[A-Za-z]", text):
            continue
        if interface and not re.fullmatch(r"[a-z0-9.]+", text):
            found.add(text)

missing = sorted(found - ARABIC.keys())
if missing:
    raise SystemExit("Missing Arabic for: " + "; ".join(missing))

catalog = {
    "sourceLanguage": "en",
    "version": "1.0",
    "strings": {
        key: {"localizations": {
            "en": {"stringUnit": {"state": "translated", "value": key}},
            "ar": {"stringUnit": {"state": "translated", "value": value}},
        }}
        for key, value in sorted(ARABIC.items())
    },
}
(root / "App" / "Localizable.xcstrings").write_text(
    json.dumps(catalog, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(f"{len(ARABIC)} strings, {len(found)} interface literals covered")
