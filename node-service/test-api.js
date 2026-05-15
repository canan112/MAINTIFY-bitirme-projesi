const fetch = require('node-fetch');

async function run() {
  try {
    const res = await fetch('http://localhost:3000/api/tedarikciler', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        firma_adi: "Test Firma",
        aktiflik: true,
        telefon: "05554443322",
        email: "test@firma.com",
        adres: "Test Adres",
        il: "Istanbul",
        ilce: "Kadikoy",
        yetkili_kisi: "Ahmet",
        vergi_no: "1234567890",
        tip: "Tedarikçi"
      })
    });
    const text = await res.text();
    console.log(res.status, text);
  } catch(e) {
    console.error(e);
  }
}
run();
