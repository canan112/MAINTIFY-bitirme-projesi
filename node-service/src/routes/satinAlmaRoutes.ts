import { Router } from "express";
import { satinAlmaKaydet, getStokDurumu, getAlimGecmisi, getParcaKategorileri, parcaSil, getStokGecmisi } from "../controllers/satinAlmaKontrol";
import { oturumKontrol, rolKontrol } from "../middlewares/yetki";

const router = Router();

router.get('/', oturumKontrol, getAlimGecmisi);
router.get('/kategoriler', oturumKontrol, getParcaKategorileri);

router.post('/',
    oturumKontrol,
    rolKontrol("YONETICI", "TEKNISYEN"),
    satinAlmaKaydet);

router.get('/stok', oturumKontrol, getStokDurumu);
router.get('/stok/gecmis', oturumKontrol, getStokGecmisi);
router.delete('/stok/:id', oturumKontrol, rolKontrol("YONETICI", "TEKNISYEN"), parcaSil);

export default router;
