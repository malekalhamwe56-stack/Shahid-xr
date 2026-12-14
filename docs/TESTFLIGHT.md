# الرفع إلى TestFlight

## مرة واحدة فقط

1. **أنشئ مفتاح API:** App Store Connect ← Users and Access ← Integrations ← App Store Connect API ← (+). الصلاحية **Admin** (مطلوبة للتوقيع التلقائي). حمّل ملف `.p8` فوراً، فهو يُحمَّل مرة واحدة. لا ترسله لأحد ولا تضعه في الكود.
2. **أضف الأسرار** في هذا المستودع: Settings ← Secrets and variables ← Actions ← New repository secret.

   | الاسم | القيمة |
   |---|---|
   | `ASC_KEY_P8` | محتوى ملف `.p8` كاملاً، مع سطري BEGIN وEND |
   | `ASC_KEY_ID` | Key ID (بجانب المفتاح) |
   | `ASC_ISSUER_ID` | Issuer ID (أعلى صفحة المفاتيح) |
   | `APPLE_TEAM_ID` | من developer.apple.com ← Membership details |

3. **سجّل المعرّف:** developer.apple.com ← Identifiers ← (+) ← App IDs ← App، وBundle ID صريح: `com.malekalhamwe.shahidxr`.
4. **أنشئ التطبيق:** App Store Connect ← Apps ← (+) New App ← iOS، واختر المعرّف أعلاه. إن كان الاسم "Shahid XR" محجوزاً فاختر اسماً آخر هنا، ولن يتغير الاسم تحت الأيقونة.

5. **فعّل Group Activities** للمعرّف نفسه في developer.apple.com ← Identifiers (لازمة للمشاهدة الجماعية SharePlay).

> الرفع السابق فشل برسالة "Error Downloading App Information"، والسبب غالباً أن التطبيق لم يُنشأ بعد في App Store Connect (الخطوة 4).

## كل رفع

GitHub ← Actions ← **Build and TestFlight** ← Run workflow. بعد نجاحه تظهر النسخة في TestFlight خلال دقائق من المعالجة. أضف نفسك في Internal Testing.
