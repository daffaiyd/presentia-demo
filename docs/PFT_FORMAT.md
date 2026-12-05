# Format file wajah `.pft` (Presentia Demo)

File `.pft` dan kode QR di fitur **Uji wajah lintas perangkat** berisi teks yang sama: data satu wajah
terdaftar (nama, ponsel asal, dan vektor wajah) agar bisa dipindah ke ponsel lain tanpa server.
Format ini hanya dipakai aplikasi demo untuk pengujian; aplikasi utama tidak pernah mengirim data wajah.

## Arti `PFT1:`

Setiap file `.pft` dan kode QR wajah selalu diawali teks `PFT1:`.

- **PFT** = *Presentia Face Template*, dan **1** = versi format. Titik dua memisahkan penanda dari data.
- **Mengenali data:** saat memindai QR atau membuka file, aplikasi memeriksa awalan ini lebih dulu. Tanpa
  `PFT1:` data langsung ditolak ("Kode ini bukan kode wajah Presentia" / "File ini bukan file wajah
  Presentia"), jadi QR atau file lain tidak pernah dicoba dibaca sebagai data wajah.
- **Versi berikutnya:** bila susunan data berubah (mis. jumlah vektor, model atau kuantisasi lain), pakai
  awalan baru seperti `PFT2:`. Pembaca lama akan menolaknya dengan aman alih-alih salah membaca. Jangan
  mengubah susunan data `PFT1` yang sudah ada.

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

## Hal penting lainnya

### Privasi: file `.pft` adalah data biometrik

- Isi file bukan foto, tetapi vektor wajah tetap **data biometrik** (data pribadi spesifik menurut UU PDP).
  Orang yang memegang file bisa mencocokkan wajah pemiliknya.
- Bagikan hanya ke ponsel tim uji, jangan unggah ke repo, grup publik atau penyimpanan umum, dan hapus
  setelah pengujian selesai.
- Aplikasi utama Presentia **tidak** punya fitur ini: di sana vektor wajah tidak pernah meninggalkan ponsel.

### Kecocokan model

- Vektor hanya bisa dibandingkan dengan vektor dari **model yang sama** (MobileFaceNet,
  `assets/models/mobilefacenet.tflite`, 192 dimensi) dan **langkah olah gambar yang sama** (potong wajah
  persegi ±1,05× kotak wajah, ubah ke 112×112, nilai piksel `(x - 127,5) / 128`, lalu dinormalisasi).
- Bila model atau olah gambar diganti, skor terhadap data lama tidak berarti lagi. Daftarkan ulang wajah dan
  pakai versi format baru (`PFT2:`).
- `decode()` tidak memeriksa dimensi terhadap model. Vektor dengan dimensi berbeda menghasilkan skor -1
  (`FaceEngine.cosine` mengembalikan -1 bila panjangnya beda), jadi selalu "tidak cocok".

### Validasi saat membaca

`FaceCode.decode()` mengembalikan `null` (ditolak) bila awalan bukan `PFT1:`, base64 rusak, data
terpotong, nama kosong, atau tidak ada vektor. Spasi/baris baru di awal-akhir teks diabaikan.

### Penamaan dan batas

- Nama dan nama ponsel dipotong ke 255 byte UTF-8.
- Nama ponsel diambil otomatis dari perangkat (merek + model, mis. `Samsung SM-A155F`). Ini yang dipakai
  untuk membedakan "ponsel sama" dan "beda ponsel" di hasil uji, jadi dua ponsel dengan model yang sama
  persis akan terbaca sebagai ponsel yang sama.
- Nama file: `wajah-<nama>.pft`, dengan karakter selain huruf/angka diganti `-`. Isi file adalah teks
  biasa (MIME `text/plain`), sama persis dengan isi QR.
- Waktu perekaman disimpan dalam milidetik sejak epoch (UTC), dipakai untuk ID dan pencegahan duplikat.

### Penyimpanan di ponsel

- Wajah terdaftar dan riwayat scan uji disimpan di `SharedPreferences` dengan kunci `face_test_v1`
  (JSON, **tidak dienkripsi**), dan bertahan sampai **Hapus semua data uji** atau aplikasi dihapus.
- Ini berbeda dari aplikasi utama, yang menyimpan vektor wajah di `flutter_secure_storage` (terenkripsi).

### Ekspor CSV hasil uji

Tombol **Ekspor CSV** di layar Hasil membuat `uji-wajah-<ponsel>-<yyyyMMdd-HHmm>.csv` dengan kolom:

| Kolom | Isi |
|---|---|
| `waktu` | Waktu scan (ISO 8601, waktu lokal ponsel) |
| `ponsel_scan` | Ponsel yang memindai |
| `nama_terdaftar` | Wajah terdaftar yang dicocokkan |
| `ponsel_daftar` | Ponsel tempat wajah itu direkam |
| `ponsel_sama` | `ya` / `tidak` |
| `orang_di_kamera` | Siapa yang sebenarnya dipindai |
| `jenis` | `asli` (orang yang sama) / `penyamar` (orang lain) |
| `cahaya` | `Terang` / `Redup` / `Cahaya dari belakang` |
| `skor` | Skor kemiripan kosinus mentah (4 desimal, titik sebagai pemisah) |
| `ambang` | Ambang saat ekspor |
| `hasil` | `cocok` / `tidak cocok` menurut ambang itu |
| `benar` | `ya` bila keputusan benar (asli diterima atau penyamar ditolak) |

Skor mentah selalu disimpan, jadi hasil bisa dihitung ulang dengan ambang lain tanpa scan ulang. CSV dari
beberapa ponsel bisa digabung untuk melihat semua pasangan ponsel.
