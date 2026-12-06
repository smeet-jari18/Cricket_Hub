# Admin kaise banate hain — CricketHub

> **Ek line me:** Firestore me `admins` collection ke andar ek document banao
> jiska **document ID = us user ka UID** ho. Doc bana = admin ban gaya. Doc
> delete karo = admin khatam. App se koi admin nahi ban sakta — ye jaan-boojh ke
> aisa rakha gaya hai (security).

---

## 1. Admin ka matlab is app me kya hai

Code me sirf ek cheez check hoti hai — `lib/services/admin_service.dart`:

```dart
Stream<bool> isAdminStream(String uid) =>
    _admins.doc(uid).snapshots().map((snap) => snap.exists);
```

Aur rules me (`firestore.rules` line 23):

```javascript
function isAdmin() {
  return signedIn() &&
    exists(/databases/$(database)/documents/admins/$(request.auth.uid));
}
```

Matlab: **`/admins/{UID}` document hai ya nahi — bas.** Uske andar kya fields
hain, usse koi farak nahi padta. Fields sirf insaan ke padhne ke liye hain.

## 2. Admin kya kar sakta hai (aur kya nahi)

Rules admin ko **sirf 3 fields** badalne dete hain — `verified`, `status`,
`updated_at`. Baaki kuch nahi:

| Admin kar sakta hai | Admin NAHI kar sakta |
|---|---|
| Ground ko approve karna (`verified: true`, `status: 'active'`) | Ground ka naam/price/photos badalna |
| Ground wapas draft me bhejna (`verified: false`, `status: 'draft'`) | Kisi aur ko admin banana (rules me `write: if false`) |
| Umpire ko approve / send back karna | Booking, payment ya user ka data chhedna |
| Verification queue dekhna (grounds + umpires) | Apni hi admin entry padhna (list sabke liye band) |

`match /admins/{uid}` me:
```
allow get:   if signedIn() && request.auth.uid == uid;   // apni entry padh sakte ho
allow list:  if false;                                   // poori list koi nahi padh sakta
allow write: if false;                                   // app se koi admin nahi ban sakta
```

**Isliye admin banane ke liye Firebase Console (ya Admin SDK) hi ek rasta hai.**
Ye achhi baat hai — agar app se admin ban sakte, to ek compromised account
khud ko admin bana leta.

---

## 3. Prerequisites (ek baar ka kaam)

| # | Cheez | Kyun |
|---|---|---|
| 1 | **Rules deploy** ho chuke hain | Warna `/admins` read allow nahi hoga aur menu me Staff section aayega hi nahi |
| 2 | Us insaan ka **app me account** bane | Tabhi uske paas UID hoga |
| 3 | Firebase Console ka access (`crickethub-dev` project) | Admin doc banane ke liye |

Rules deploy karna:

```bash
cd cricket_hub
firebase login
firebase use crickethub-dev
firebase deploy --only firestore:rules
```

> Agar rules deploy nahi hain, pehle wo karo — `docs/` me poora
> `firestore.rules` hai. Bina deploy, app ya to sab mana kar dega ya (test mode
> me) sab khol dega — dono galat hai.

---

## 4. Step-by-step: admin banana

### Step 1 — Us user se app me login karo

Naya admin banane wale ko **pehle apne phone/app me sign-up karna hoga** (phone +
OTP). Bina account, UID exist nahi karta.

### Step 2 — UID nikaalo

Teen tareeke — koi ek:

**A. Firebase Console → Authentication (sabse aasan)**

1. https://console.firebase.google.com/project/crickethub-dev/authentication/users
2. List me us user ko dhundo (phone number se)
3. **User UID** column copy karo — kuch aisa: `Xk3pQ7vN2mR8sT1uW4yZ`

**B. Firestore me `users` collection se**

1. Console → Firestore Database → `users`
2. Document ID hi UID hai. kis user ka hai pata karne ke liye andar
   `display_name` / `phone` dekho.

**C. App se (agar wo already logged-in hai)** — abhi UI me apna UID dikhane ki
jagah nahi hai, to A ya B use karo.

### Step 3 — Firestore me admin document banao

1. Console → **Firestore Database** → `Start collection` (ya jo collection list
   khuli hai, usme `+ Add collection`)
2. **Collection ID:** `admins` — bilkul aisa hi, chhote letters, plural
3. **Document ID:** yahan Step 2 ka **UID paste karo** (Auto-ID mat dabao)
4. Fields (sirf documentation ke liye — check inpe nahi hota):

   | Field | Type | Value |
   |---|---|---|
   | `role` | string | `admin` |
   | `note` | string | `Owner` ya us insaan ka naam |
   | `created_at` | timestamp | ab ka time |

5. **Save**

> ⚠️ **Sabse common galti:** document ID me UID ke bajaye koi naam likh dena
> (`rahul`, `admin1`). Tab admin kaam nahi karega — ID **exactly** UID hona chahiye.

### Step 4 — App me verify karo

1. Us user ke phone pe app **poori band karke dobara kholo** (stream turant
   update hota hai, par restart se pakka pata chalta hai)
2. **Menu** kholo
3. Ab ek naya section dikhega: **"Staff"** → **"Verification queue"**
4. Andar pending grounds aur umpires dikhenge, har ek par **Approve** /
   **Send back** buttons

Agar section nahi dikha:

| Check | Kaise |
|---|---|
| Doc ID = UID? | Firestore me doc ID aur Authentication wala UID side-by-side rakho — letter by letter |
| Collection ka naam `admins`? | `admin` ya `Admins` galat hai |
| Rules deploy? | Console → Firestore → Rules tab, upar "Published" timestamp dekho |
| Galat account? | App me jo logged-in hai wahi UID hona chahiye |
| Restart kiya? | App kill karke dobara kholo |

### Step 5 — Admin hatana

Firestore me `admins/{uid}` document **delete** kar do. App me Staff section
turant gayab ho jayega. Koi "role revert" script nahi chahiye.

---

## 5. Pehla admin kaun banega?

Ye classic "chicken-and-egg" hai: rules me `write: if false` hai, to **koi bhi
admin app se doosra admin nahi bana sakta**. Pehla admin sirf:

- **Firebase Console** (jaisa Step 3 me), ya
- **Admin SDK** — service account key se ek chhota script

Console wala rasta theek hai. Project owner hi Console khol sakta hai, aur ye
hi expected hai: admin banana ek **owner-level** decision hona chahiye.

Agar aage chal ke chaho ki ek admin doosre ko bana sake, to rule badalna padega:

```javascript
match /admins/{uid} {
  allow get:   if signedIn() && request.auth.uid == uid;
  allow list:  if false;
  allow create: if isAdmin() && request.resource.id.size() > 20;   // ⚠️ soch samajh ke
  allow delete: if isAdmin() && request.auth.uid != uid;           // khud ko mat hata sake
}
```

Main ise **recommend nahi karta** jab tak team chhoti hai — Console se banane me
10 second lagte hain aur attack surface kam rehta hai.

---

## 6. Local testing (emulator) me admin banana

Emulator pe Console nahi hota, to `admins` doc manually banao:

```bash
# 1. Rules + emulator chalao
firebase emulators:start --only firestore,auth

# 2. Demo data seed karo (users + ground + umpire), UIDs print hote hain
python3 tools/seed_emulator.py

# 3. Jo UID admin banana hai, uske liye doc banao (UID apna daalo)
curl -X PATCH \
  "http://localhost:8080/v1/projects/demo-crickethub/databases/(default)/documents/admins/<UID>" \
  -H "Authorization: Bearer owner" \
  -H "Content-Type: application/json" \
  -d '{"fields":{"role":{"stringValue":"admin"}}}'
```

Emulator me rules enforce nahi hote jab `Authorization: Bearer owner` bhejte ho —
isliye ye bypass sirf local testing ke liye chalta hai.

---

## 7. Kaun-kaun admin hone chahiye (recommendation)

| Role | Admin? | Kyun |
|---|---|---|
| App owner / aap | ✅ Haan | Approvals karni hain |
| Trusted operations person | ✅ Haan | Aap available na ho to queue na ruke |
| Ground owner | ❌ Nahi | Apna hi listing approve kar lega |
| Umpire | ❌ Nahi | Same reason |
| Regular player | ❌ Nahi | Zaroorat nahi |

Har admin ko **apna** account do — shared login mat karo. Kyun? Audit trail
(`updated_at` par kaun tha) aur ek account leak hone par nuksan kam.

---

## Quick reference

```
Collection:  admins
Document ID: <user ka UID>          ← Authentication → Users se copy
Fields:      role = "admin"         (optional, sirf documentation)
             note = "Owner"         (optional)
             created_at = now       (optional)

Admin banao:  doc create  → app restart → Menu → Staff → Verification queue
Admin hatao:  doc delete  → app restart
```
