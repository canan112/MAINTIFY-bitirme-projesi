const { PrismaClient } = require('@prisma/client');
const prisma = new PrismaClient();

async function run() {
  try {
    const firma_adi = "Test Servis " + Date.now();
    const telefon = "05555555555"; // Let's use a static phone to trigger unique constraint
    const email = "test@test.com";
    const adres = "Test adres";
    const il = "Test il";
    const ilce = "Test ilce";
    const uzmanlik_alani = "Mekanik";
    const sorumlu_ad = "Ahmet Yilmaz";
    const sorumlu_telefon = "05555555555";

    let iletisim_id;
    if (telefon || email || adres || il || ilce) {
        const yeniIletisim = await prisma.iletisim.create({
            data: {
                telefon: telefon ? String(telefon) : null,
                mail: email ? String(email) : null,
                acik_adres: adres ? String(adres) : null,
                il: il ? String(il) : null,
                ilce: ilce ? String(ilce) : null,
            }
        });
        iletisim_id = yeniIletisim.iletisim_id;
    }

    const yeniServisFirmasi = await prisma.servis_firma.create({
        data: { firma_adi: String(firma_adi), aktiflik: true, iletisim_id }
    });

    if (uzmanlik_alani) {
        await prisma.servis_firma_uzmanlik.create({
            data: { servis_firma_id: yeniServisFirmasi.servis_firma_id, uzmanlik_adi: String(uzmanlik_alani) }
        });
    }

    if (sorumlu_ad) {
        const parts = String(sorumlu_ad).trim().split(/\s+/);
        const ad = parts[0];
        const soyadParts = parts.slice(1);
        await prisma.servis_sorumlusu.create({
            data: {
                servis_firma_id: yeniServisFirmasi.servis_firma_id,
                ad: ad || String(sorumlu_ad).trim(),
                soyad: soyadParts.join(" ") || "-",
                telefon: sorumlu_telefon ? String(sorumlu_telefon) : String(telefon || "Belirtilmedi"),
                aktiflik: true,
                unvan: null,
                sorumlu_adi: String(sorumlu_ad).trim()
            }
        });
    }

    console.log("Servis eklendi:", yeniServisFirmasi);
  } catch (err) {
    console.error("HATA OLUSTU:");
    console.error(err);
  } finally {
    await prisma.$disconnect();
  }
}
run();
