"""
Açık veri kaynağından ırk kataloğu çeker.

Kaynak : https://dog.ceo/dog-api/  (Dog CEO API — ücretsiz, anahtar gerektirmez)
Lisans : Açık kullanım (veri köpek ırkı adlarından oluşur)
Çıktı  : Data/breeds.csv

Ödev şartı (5. bölüm): "API üzerinden veri çekme, CSV dosyalarını otomatik
işleme". Bu betik REST API'den veri çeker, temizler, tekrarları ayıklar ve
uygulamanın kullandığı CSV dosyasını üretir.

Kullanım:
    python Scripts/fetch_breeds.py

Betik ağa erişemezse `Data/breeds.csv` dosyasına dokunmaz ve açıklayıcı hata
verir; uygulama mevcut CSV ile çalışmaya devam eder (çevrimdışı güvenli).
"""
from __future__ import annotations

import csv
import json
import sys
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import EXPORT_DATA_DIR  # noqa: E402

API_URL = "https://dog.ceo/api/breeds/list/all"
OUTPUT = EXPORT_DATA_DIR / "breeds.csv"

#: ırk adını okunur biçime çevirmek için özel yazımlar
DISPLAY = {
    "affenpinscher": "Affenpinscher", "african": "African Wild Dog",
    "airedale": "Airedale Terrier", "akita": "Akita", "appenzeller": "Appenzeller",
    "australian": "Australian", "bakharwal": "Bakharwal", "basenji": "Basenji",
    "beagle": "Beagle", "bluetick": "Bluetick Coonhound", "bolognese": "Bolognese",
    "borzoi": "Borzoi", "bouvier": "Bouvier des Flandres", "boxer": "Boxer",
    "brabancon": "Brabançon", "briard": "Briard", "buhund": "Buhund",
    "bulldog": "Bulldog", "bullterrier": "Bull Terrier", "cattledog": "Cattle Dog",
    "cavapoo": "Cavapoo", "chihuahua": "Chihuahua", "chinook": "Chinook",
    "chippiparai": "Chippiparai", "chow": "Chow Chow", "clumber": "Clumber Spaniel",
    "cockapoo": "Cockapoo", "collie": "Collie", "coonhound": "Coonhound",
    "corgi": "Corgi", "cotondetulear": "Coton de Tulear", "dachshund": "Dachshund",
    "dalmatian": "Dalmatian", "dane": "Great Dane", "danish": "Danish",
    "deerhound": "Deerhound", "dhole": "Dhole", "dingo": "Dingo",
    "doberman": "Doberman", "elkhound": "Elkhound", "entlebucher": "Entlebucher",
    "eskimo": "American Eskimo", "finnish": "Finnish", "germanshepherd": "German Shepherd",
    "greyhound": "Greyhound", "groenendael": "Groenendael", "havanese": "Havanese",
    "hound": "Hound", "husky": "Husky", "keeshond": "Keeshond", "kelpie": "Kelpie",
    "komondor": "Komondor", "kuvasz": "Kuvasz", "labradoodle": "Labradoodle",
    "labrador": "Labrador Retriever", "leonberg": "Leonberger", "lhasa": "Lhasa Apso",
    "malamute": "Alaskan Malamute", "malinois": "Belgian Malinois",
    "maltese": "Maltese", "mastiff": "Mastiff", "mexicanhairless": "Mexican Hairless",
    "mix": "Mixed Breed", "mountain": "Mountain Dog", "newfoundland": "Newfoundland",
    "otterhound": "Otterhound", "ovcharka": "Ovcharka", "papillon": "Papillon",
    "pekinese": "Pekingese", "pembroke": "Pembroke Welsh Corgi",
    "pinscher": "Pinscher", "pitbull": "Pit Bull", "pointer": "Pointer",
    "pomeranian": "Pomeranian", "poodle": "Poodle", "pug": "Pug",
    "puggle": "Puggle", "pyrenees": "Pyrenean", "redbone": "Redbone Coonhound",
    "retriever": "Retriever", "ridgeback": "Ridgeback", "rottweiler": "Rottweiler",
    "saluki": "Saluki", "samoyed": "Samoyed", "schipperke": "Schipperke",
    "schnauzer": "Schnauzer", "segugio": "Segugio", "setter": "Setter",
    "sharpei": "Shar Pei", "sheepdog": "Sheepdog", "shiba": "Shiba Inu",
    "shihtzu": "Shih Tzu", "spaniel": "Spaniel", "spitz": "Spitz",
    "springer": "Springer", "stbernard": "St. Bernard", "terrier": "Terrier",
    "tervuren": "Tervuren", "vizsla": "Vizsla", "waterdog": "Water Dog",
    "weimaraner": "Weimaraner", "whippet": "Whippet", "wolfhound": "Wolfhound",
}

#: ırkın yaklaşık yetişkin ağırlık sınıfı — klinik kullanım için kaba sınıf
SIZE_BY_KEY = {
    "chihuahua": "kucuk", "pomeranian": "kucuk", "maltese": "kucuk",
    "papillon": "kucuk", "pekinese": "kucuk", "pug": "kucuk", "sharpei": "kucuk",
    "dachshund": "kucuk", "bolognese": "kucuk", "havanese": "kucuk",
    "bulldog": "orta", "beagle": "orta", "corgi": "orta", "collie": "orta",
    "boxer": "orta", "dalmatian": "orta", "husky": "orta", "pitbull": "orta",
    "setter": "orta", "spaniel": "orta", "springer": "orta", "whippet": "orta",
    "terrier": "orta", "sheepdog": "orta", "chow": "orta", "akita": "buyuk",
    "malamute": "buyuk", "rottweiler": "buyuk", "doberman": "buyuk",
    "germanshepherd": "buyuk", "labrador": "buyuk", "retriever": "buyuk",
    "newfoundland": "buyuk", "mastiff": "buyuk", "dane": "buyuk",
    "stbernard": "buyuk", "pyrenees": "buyuk", "leonberg": "buyuk",
}


def fetch() -> dict:
    with urllib.request.urlopen(API_URL, timeout=20) as response:
        payload = json.load(response)
    if payload.get("status") != "success":
        raise RuntimeError(f"API beklenmeyen yanıt döndü: {payload.get('status')}")
    return payload["message"]


def build_rows(breeds: dict) -> list[dict]:
    rows = []
    for key, sub_breeds in sorted(breeds.items()):
        base = DISPLAY.get(key, key.title())
        if sub_breeds:
            for sub in sorted(sub_breeds):
                rows.append({
                    "breed_key": f"{key}/{sub}",
                    "species": "Köpek",
                    "name": f"{sub.title()} {base}",
                    "size_class": SIZE_BY_KEY.get(key, "orta"),
                    "source": "dog.ceo API",
                })
        else:
            rows.append({
                "breed_key": key,
                "species": "Köpek",
                "name": base,
                "size_class": SIZE_BY_KEY.get(key, "orta"),
                "source": "dog.ceo API",
            })

    # Tekrarları ayıkla (aynı görünen ad)
    seen, unique = set(), []
    for row in rows:
        if row["name"] in seen:
            continue
        seen.add(row["name"])
        unique.append(row)
    return unique


def main() -> None:
    print(f"Kaynak: {API_URL}")
    try:
        breeds = fetch()
    except Exception as exc:                       # noqa: BLE001 - ağ hatası
        print(f"! API'ye erişilemedi: {exc}")
        print(f"  Mevcut dosya korunuyor: {OUTPUT}")
        sys.exit(1)

    print(f"  API'den {len(breeds)} ana ırk alındı")

    rows = build_rows(breeds)
    EXPORT_DATA_DIR.mkdir(parents=True, exist_ok=True)
    with OUTPUT.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=[
            "breed_key", "species", "name", "size_class", "source"])
        writer.writeheader()
        writer.writerows(rows)

    print(f"  Temizlik sonrası {len(rows)} ırk kaydı yazıldı")
    print(f"  Çıktı: {OUTPUT}")


if __name__ == "__main__":
    main()
