# Format file wajah `.pft` (Presentia Demo)

File `.pft` dan kode QR di fitur **Uji wajah lintas perangkat** berisi teks yang sama: data satu wajah
terdaftar (nama, ponsel asal, dan vektor wajah) agar bisa dipindah ke ponsel lain tanpa server.
Format ini hanya dipakai aplikasi demo untuk pengujian; aplikasi utama tidak pernah mengirim data wajah.

## File yang perlu dibaca

| File | Isi yang relevan |
|---|---|
| `lib/facetest/face_test_data.dart` | **`FaceCode`**: `encode()` dan `decode()` format `.pft`/QR. Juga `TestPerson` (data wajah), `TestScan` (satu percobaan scan), `PairStats` (ringkasan per pasangan ponsel), `toCsv()`, dan `FaceTestStore` (penyimpanan lokal). |
| `lib/facetest/face_test_screens.dart` | Layar uji: tampilkan QR + **Bagikan sebagai file** (`_personSheet`, menulis `wajah-<nama>.pft`), impor dari QR (`_QrImportScreen`, `mobile_scanner`) atau file (`FilePicker`), uji scan, hasil dan ekspor CSV. |
| `lib/services/face_engine.dart` | Asal vektor: ML Kit (deteksi + liveness) dan MobileFaceNet TFLite (vektor 192 dimensi), `normalize()`, `cosine()`, `matchScore()`. |
| `lib/screens/face_enroll_screen.dart` | Perekaman otomatis yang menghasilkan vektor (rata-rata + 3 sampel). |
| `test/face_test_test.dart` | Contoh pemakaian dan bukti bahwa pembulatan 8 bit menggeser skor < 0,01. |

## Struktur

Teks: `PFT1:` diikuti **base64url** (dengan padding `=`) dari deretan byte berikut. Semua angka
multi-byte **big-endian**.

| Urutan | Panjang | Isi |
|---|---|---|
| 1 | 1 byte | `n` = panjang nama dalam byte (maks. 255) |
| 2 | `n` byte | nama, UTF-8 |
| 3 | 1 byte | `m` = panjang nama ponsel asal (maks. 255) |
| 4 | `m` byte | nama ponsel asal, UTF-8 (mis. `Samsung SM-A155F`) |
| 5 | 8 byte | waktu perekaman, int64, milidetik sejak epoch |
| 6 | 1 byte | `k` = jumlah vektor (aplikasi: 4, yaitu rata-rata + 3 sampel) |
| 7 | 2 byte | `dim` = dimensi tiap vektor, uint16 (MobileFaceNet: 192) |
| 8 | `k` × (4 + `dim`) byte | untuk tiap vektor: **skala** float32, lalu `dim` nilai **int8** |

Ukuran tipikal: 4 × (4 + 192) + ±40 byte ≈ 820 byte, atau ±1,1 KB setelah base64. Itu muat di satu kode
QR (koreksi galat L).

## Kuantisasi

Vektor wajah sudah dinormalisasi (panjang 1), jadi tiap komponennya kecil. Agar muat di QR, tiap vektor
disimpan 8 bit dengan skalanya sendiri:

```
skala = max(|v[i]|)                      (1 bila vektor nol)
q[i]  = round(v[i] / skala * 127), dibatasi -127..127
```

Saat dibaca kembali:

```
v[i] = q[i] / 127 * skala
v    = normalize(v)                      (dibagi panjangnya agar kembali ke panjang 1)
```

Pembulatan ini menggeser skor kemiripan kosinus kurang dari 0,01 (diuji di `test/face_test_test.dart`),
jauh lebih kecil dari selisih yang diukur dalam uji lintas perangkat.

## Identitas dan duplikat

Saat diimpor, ID wajah dibuat dari nama, ponsel asal dan waktu perekaman (`TestPerson.makeId`). Wajah yang
sama yang diimpor dua kali ditolak ("sudah ada di ponsel ini"). Wajah hasil impor ditandai
`imported: true`.

## Contoh membaca di bahasa lain (Python)

```python
import base64, struct

def read_pft(text):
    assert text.startswith("PFT1:")
    b = base64.urlsafe_b64decode(text[5:])
    o = 0
    def s():
        nonlocal o
        n = b[o]; o += 1
        v = b[o:o + n].decode("utf-8"); o += n
        return v
    name, device = s(), s()
    created_ms, = struct.unpack_from(">q", b, o); o += 8
    count = b[o]; o += 1
    dim, = struct.unpack_from(">H", b, o); o += 2
    vectors = []
    for _ in range(count):
        scale, = struct.unpack_from(">f", b, o); o += 4
        q = struct.unpack_from(f">{dim}b", b, o); o += dim
        v = [x / 127 * scale for x in q]
        norm = sum(x * x for x in v) ** 0.5 or 1
        vectors.append([x / norm for x in v])
    return name, device, created_ms, vectors
```

Skor kecocokan = kemiripan kosinus tertinggi antara vektor hasil scan dan setiap vektor tersimpan
(`FaceEngine.matchScore`). Cocok bila skor ≥ ambang (bawaan 0,62, bisa diubah di aplikasi demo).
