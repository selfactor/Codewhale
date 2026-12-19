# Agent fleet (Armada Agen)

Agent fleet adalah control plane yang mengutamakan lokal (*local-first*) untuk eksekusi banyak pekerja (*multi-worker*) yang tahan lama. Fleet **bukanlah** mesin eksekusi terpisah: worker fleet adalah eksekusi `stui exec` tanpa antarmuka yang diluncurkan dan dilacak secara permanen oleh Runtime.

**Fleet** adalah nama publik untuk inventaris model pengguna: siapa yang ada di
roster dan anggota mana yang dipilih. Ledger `.stui/fleet.jsonl`,
`.stui/fleet/`, tabel konfigurasi `[fleet]`, dan flag Workflow `--fleet`
menggunakan nama yang sama.

Gunakan fleet daripada pembagian tugas agen yang berumur pendek ketika pekerjaan membutuhkan percobaan ulang (*retry*), ketahanan terhadap mode tidur/restart komputer, eksekusi jarak jauh, bukti tanda terima (*receipts*), atau jejak audit ber-ledger.

---

## Perintah Dasar CLI fleet

```sh
stui fleet init
stui fleet run tasks.json --max-workers 4
stui fleet status
stui fleet inspect <worker-id>
stui fleet logs <worker-id>
stui fleet artifacts <worker-id>
stui fleet interrupt <worker-id>
stui fleet restart <worker-id>
stui fleet resume <run-id>
stui fleet stop --all
```

`stui fleet resume <run-id>` adalah perintah pemulihan setelah sistem terhenti: perintah ini memutar ulang ledger, merekonsiliasi tugas yang terhenti (Mencoba lagi sesuai anggaran tugas, atau melaporkannya jika gagal), lalu menampilkan status setelah pemulihan. Perintah ini aman dijalankan setelah laptop terbangun dari mode tidur atau setelah restart runtime.

---

## Lokasi Penyimpanan Status

Status fleet disimpan di dalam ruang kerja di bawah `.stui/fleet.jsonl`. Log pekerja dan log adapter disimpan di bawah `.stui/fleet/` dan `.stui/fleet-host/`.

### Perbedaan Status fleet dan Worker Sesi

- Perintah TUI `/fleet status` dan perintah shell `stui fleet status` membaca ledger fleet persisten yang sama di `.stui/fleet.jsonl`.
- Gunakan `/subagents`, `/fleet workers`, atau Tab / `w` dari roster `/fleet` untuk menampilkan sub-agen yang hanya terhubung ke sesi TUI saat ini.

---

## Bentuk Spesifikasi Tugas

`stui fleet run` menerima JSON atau TOML dalam salah satu dari tiga bentuk, yang dipilih dari strukturnya sebelum field apa pun dibaca:

- **dokumen** — objek dengan `tasks` (serta opsional `name`, `labels`, `workers`, `usage_ceiling`);
- **array tugas** — array JSON berisi objek tugas;
- **tugas tunggal** — satu objek tugas dengan `id` / `instructions` di tingkat teratas (JSON atau TOML; file TOML tidak pernah berupa array tugas).

Karena bentuk dipilih lebih dulu, spesifikasi yang rusak melaporkan masalah sebenarnya, misalnya ``JSON spec document at tasks[1] (id "review"): missing field `instructions` ``. Contoh [`docs/examples/fleet-dogfood.toml`](../examples/fleet-dogfood.toml) diuji oleh test suite sehingga tetap valid.
