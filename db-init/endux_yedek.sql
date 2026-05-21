


SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;


COMMENT ON SCHEMA "public" IS 'standard public schema';



CREATE EXTENSION IF NOT EXISTS "pg_stat_statements" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "pgcrypto" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "supabase_vault" WITH SCHEMA "vault";






CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA "extensions";






CREATE TYPE "public"."du_ort_yuk" AS ENUM (
    'DUSUK',
    'ORTA',
    'YUKSEK'
);


ALTER TYPE "public"."du_ort_yuk" OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."fn_bakim_girince_arizayi_kapat"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
BEGIN
    UPDATE public.ariza_kaydi
    SET bitis_zamani = NEW.bakim_tarihi
    WHERE makine_id = NEW.makine_id 
    AND bitis_zamani IS NULL;

    RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."fn_bakim_girince_arizayi_kapat"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."fnk_stok_hareket_kaydet"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
BEGIN
    -- Eğer yeni bir parca ekleniyorsa (INSERT)
    IF (TG_OP = 'INSERT') THEN
        INSERT INTO public.parca_stok_hareketleri (parca_id, eklenen_miktar)
        VALUES (NEW.parca_id, NEW.stok_miktari);
        
    -- Eğer var olan parçanın stoğu güncelleniyorsa (UPDATE)
    ELSIF (TG_OP = 'UPDATE') THEN
        -- Sadece stok miktarı değiştiyse kayıt at
        IF (OLD.stok_miktari IS DISTINCT FROM NEW.stok_miktari) THEN
            INSERT INTO public.parca_stok_hareketleri (parca_id, eklenen_miktar)
            VALUES (NEW.parca_id, (NEW.stok_miktari - OLD.stok_miktari));
        END IF;
    END IF;
    RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."fnk_stok_hareket_kaydet"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."func_form_sonrasi_tetikle"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
begin
  -- Not: pr_makine_operator prosedürü mevcut değilse bu trigger hata verir.
  -- Gerekirse bu satırı düzenleyin.
  return NEW;
end;
$$;


ALTER FUNCTION "public"."func_form_sonrasi_tetikle"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_sorular"("p_makine_id" integer) RETURNS TABLE("soru_tipi" "text", "id" integer, "madde_adi" "text", "teknik_parametre" "text", "kritiklik_durumu" boolean)
    LANGUAGE "sql"
    AS $$
    -- 1. Genel Sorular
    SELECT 
        'genel'::text AS soru_tipi,
        gs.genel_soru_id AS id,
        gs.madde_adi::text,
        gs.teknik_parametre::text,
        gs.kritiklik_durumu
    FROM public.genel_sorular gs
    WHERE gs.aktiflik = true

    UNION ALL

    -- 2. Makineye Özel Sorular
    SELECT 
        'ozel'::text AS soru_tipi,
        km.madde_id AS id,
        km.madde_adi::text,
        km.teknik_parametre::text,
        km.kritiklik_durumu
    FROM public.makine m
    JOIN public.kontrol_sablonu ks 
        ON m.makine_tur_id = ks.makine_tur_id
    JOIN public.kontrol_maddesi km 
        ON ks.sablon_id = km.sablon_id
    WHERE m.makine_id = p_makine_id
      AND ks.aktiflik = true;
$$;


ALTER FUNCTION "public"."get_sorular"("p_makine_id" integer) OWNER TO "postgres";


CREATE PROCEDURE "public"."pr_ariza_kayit"(IN "p_makine_adi" character varying, IN "p_ariza_tur_adi" character varying, IN "p_tespit_kaynagi" character varying, IN "p_aciklama" "text", IN "p_baslangic_zamani" "date")
    LANGUAGE "plpgsql"
    AS $$
DECLARE
    v_makine_id INTEGER;
    v_tur_id INTEGER;
BEGIN
    SELECT makine_id INTO v_makine_id 
    FROM public.makine 
    WHERE LOWER(makine_adi) = LOWER(p_makine_adi);

    IF v_makine_id IS NULL THEN
        RAISE EXCEPTION 'Makine bulunamadı: %', p_makine_adi;
    END IF;

    SELECT ariza_tur_id INTO v_tur_id 
    FROM public.ariza_turu 
    WHERE LOWER(ariza_tur) = LOWER(p_ariza_tur_adi);

    IF v_tur_id IS NULL THEN
        INSERT INTO public.ariza_turu (ariza_tur) 
        VALUES (p_ariza_tur_adi) 
        RETURNING ariza_tur_id INTO v_tur_id;
    END IF;

    INSERT INTO public.ariza_kaydi (
        makine_id, ariza_tur_id, makine_adi,
        ariza_tespit_kaynagi, ariza_aciklama, 
        baslangic_zamani, olusturma_tarihi
    )
    VALUES (
        v_makine_id, v_tur_id, p_makine_adi,
        p_tespit_kaynagi, p_aciklama, 
        p_baslangic_zamani, CURRENT_TIMESTAMP
    );
END;
$$;


ALTER PROCEDURE "public"."pr_ariza_kayit"(IN "p_makine_adi" character varying, IN "p_ariza_tur_adi" character varying, IN "p_tespit_kaynagi" character varying, IN "p_aciklama" "text", IN "p_baslangic_zamani" "date") OWNER TO "postgres";


CREATE PROCEDURE "public"."pr_kontrol_kaydet"(IN "p_makine_id" integer, IN "p_kullanici_id" integer, IN "p_sablon_id" integer, IN "p_genel_not" "text", IN "p_cevaplar" "jsonb")
    LANGUAGE "plpgsql"
    AS $$
DECLARE
    v_form_id INT;
    v_cevap RECORD;
BEGIN
    INSERT INTO public.gunluk_kontrol_formu (
        makine_id, kullanici_id, sablon_id, kontrol_tarihi, genel_not
    )
    VALUES (
        p_makine_id, p_kullanici_id, p_sablon_id, CURRENT_DATE, p_genel_not
    )
    RETURNING form_id INTO v_form_id;

    FOR v_cevap IN SELECT * FROM jsonb_to_recordset(p_cevaplar) 
        AS x(res_id INT, s_durum VARCHAR, s_deger VARCHAR, s_not TEXT)
    LOOP
        INSERT INTO public.form_madde_cevap (
            form_id, soru_referans_id, 
            durum, girilen_deger, aciklama
        )
        VALUES (
            v_form_id, v_cevap.res_id, 
            v_cevap.s_durum, v_cevap.s_deger, v_cevap.s_not
        );
    END LOOP;
END;
$$;


ALTER PROCEDURE "public"."pr_kontrol_kaydet"(IN "p_makine_id" integer, IN "p_kullanici_id" integer, IN "p_sablon_id" integer, IN "p_genel_not" "text", IN "p_cevaplar" "jsonb") OWNER TO "postgres";


CREATE PROCEDURE "public"."pr_makine_operator"(IN "p_operator_id" integer, IN "p_makine_id" integer)
    LANGUAGE "plpgsql"
    AS $$
BEGIN
    -- operatörün kapanmamış önceki oturumlarını kapattık
    UPDATE public.makine_kullanim 
    SET bitis_zamani = CURRENT_TIMESTAMP 
    WHERE kullanici_id = p_operator_id AND bitis_zamani IS NULL;

    -- yeni oturum için kayıt açtık
    INSERT INTO public.makine_kullanim(kullanici_id, makine_id, baslangic_zamani, bitis_zamani)
    VALUES(p_operator_id, p_makine_id, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP);
END;
$$;


ALTER PROCEDURE "public"."pr_makine_operator"(IN "p_operator_id" integer, IN "p_makine_id" integer) OWNER TO "postgres";


CREATE PROCEDURE "public"."sp_bakim_ekle"(IN "p_makine_adi" character varying, IN "p_bakim_yapan_telefon" character varying, IN "p_servis_firma_adi" character varying, IN "p_bakim_maliyet" numeric, IN "p_aciklama" "text", IN "p_bakim_turu_adi" character varying, IN "p_durus_suresi" numeric, IN "p_firma_telefon" character varying, IN "p_parca_verisi" "jsonb" DEFAULT '[]'::"jsonb")
    LANGUAGE "plpgsql"
    AS $$
DECLARE
    v_makine_id integer;
    v_ic_personel_id integer;   
    v_dis_servis_id integer;    
    v_servis_firma_id integer;  
    v_ariza_id integer;         
    v_bakim_tur_id integer;     
    v_yeni_bakim_id integer;
    v_parca_id integer;
    v_kayit record;
BEGIN
    -- 1. Makine Bul
    SELECT makine_id INTO v_makine_id FROM public.makine WHERE UPPER(TRIM(makine_adi)) = UPPER(TRIM(p_makine_adi));
    IF v_makine_id IS NULL THEN RAISE EXCEPTION 'Makine bulunamadı!'; END IF;

    -- 2. Arıza Bul
    SELECT ariza_id INTO v_ariza_id FROM public.ariza_kaydi WHERE makine_id = v_makine_id ORDER BY ariza_id DESC LIMIT 1;
    IF v_ariza_id IS NULL THEN RAISE EXCEPTION 'Bu makineye ait bir arıza kaydı bulunamadı!'; END IF;
	
    -- 3. Firma Bul
    SELECT servis_firma_id INTO v_servis_firma_id FROM public.servis_firma WHERE UPPER(TRIM(firma_adi)) = UPPER(TRIM(p_servis_firma_adi));
    IF v_servis_firma_id IS NULL THEN RAISE EXCEPTION 'Servis Firma bulunamadı!'; END IF;

    -- 4. Personel Tespit Et
    SELECT kullanici_id INTO v_ic_personel_id FROM public.kullanici WHERE TRIM(telefon) = TRIM(p_bakim_yapan_telefon);

    IF v_ic_personel_id IS NULL THEN
        SELECT sorumlu_id INTO v_dis_servis_id FROM public.servis_sorumlusu WHERE TRIM(telefon) = TRIM(p_bakim_yapan_telefon);
        IF v_dis_servis_id IS NULL THEN
            RAISE EXCEPTION 'Bu telefona ait personel (iç/dış) bulunamadı!';
        END IF;
    END IF;

    -- 5. Bakım Türü Kontrolü
    SELECT bakim_tur_id INTO v_bakim_tur_id FROM public.bakim_turu WHERE UPPER(TRIM(bakim_tur_adi)) = UPPER(TRIM(p_bakim_turu_adi));

    IF v_bakim_tur_id IS NULL THEN
        INSERT INTO public.bakim_turu (bakim_tur_adi) 
        VALUES (INITCAP(TRIM(p_bakim_turu_adi)))
        RETURNING bakim_tur_id INTO v_bakim_tur_id;
    END IF;

    -- 6. Bakım Kaydı Insert
    INSERT INTO public.bakim_kaydi (
        makine_id, kullanici_id, sorumlu_id, servis_firma_id, 
        bakim_tarihi, bakim_maliyet, aciklama, ariza_id, 
        bakim_tur_id, durus_suresi
    ) VALUES (
        v_makine_id, v_ic_personel_id, v_dis_servis_id, v_servis_firma_id,             
        CURRENT_TIMESTAMP, p_bakim_maliyet, p_aciklama, v_ariza_id, 
        v_bakim_tur_id, p_durus_suresi
    ) RETURNING bakim_id INTO v_yeni_bakim_id;

  -- 7. Parça Değişimi (Parça Kontrolü ve Zorunlu Kayıt)
    IF p_parca_verisi IS NOT NULL AND jsonb_array_length(p_parca_verisi) > 0 THEN
        FOR v_kayit IN SELECT * FROM jsonb_to_recordset(p_parca_verisi) AS x(parca text, adet integer)
        LOOP
            -- 7.1. Parçayı isme göre ara
            SELECT parca_id INTO v_parca_id 
            FROM public.parca 
            WHERE UPPER(TRIM(parca_adi)) = UPPER(TRIM(v_kayit.parca)) 
            LIMIT 1;

            -- 7.2. Parça bulunamazsa hata fırlat ve işlemi durdur
            IF v_parca_id IS NULL THEN
                RAISE EXCEPTION 'Hata: "%" isimli parça sistemde tanımlı değil! Lütfen önce parçayı sisteme ekleyin.', v_kayit.parca;
            END IF;

            -- 7.3. Parça varsa değişimi kaydet
            INSERT INTO public.parca_degisim (
                bakim_id, 
                parca_id, 
                adet
            ) VALUES (
                v_yeni_bakim_id, 
                v_parca_id, 
                COALESCE(v_kayit.adet, 1)
            );
			UPDATE public.parca 
            SET stok_miktari = stok_miktari - COALESCE(v_kayit.adet, 1)
            WHERE parca_id = v_parca_id;
        END LOOP;
    END IF;

    RAISE NOTICE 'Bakım ve parça değişimleri başarıyla kaydedildi.';

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION 'İşlem sırasında hata oluştu: %', SQLERRM;
END;
$$;


ALTER PROCEDURE "public"."sp_bakim_ekle"(IN "p_makine_adi" character varying, IN "p_bakim_yapan_telefon" character varying, IN "p_servis_firma_adi" character varying, IN "p_bakim_maliyet" numeric, IN "p_aciklama" "text", IN "p_bakim_turu_adi" character varying, IN "p_durus_suresi" numeric, IN "p_firma_telefon" character varying, IN "p_parca_verisi" "jsonb") OWNER TO "postgres";


CREATE PROCEDURE "public"."sp_garanti_firmasi_kaydet"(IN "p_garanti_firma_adi" character varying, IN "p_telefon" character varying, IN "p_email" character varying, IN "p_il" character varying, IN "p_ilce" character varying, IN "p_acik_adres" character varying, INOUT "p_out_garanti_firma_id" integer DEFAULT NULL::integer)
    LANGUAGE "plpgsql"
    AS $$
DECLARE
    v_iletisim_id INTEGER;
    v_clean_g_firma VARCHAR := UPPER(TRIM(p_garanti_firma_adi));
BEGIN
    SELECT iletisim_id INTO v_iletisim_id 
    FROM iletisim 
    WHERE telefon = p_telefon;

    IF v_iletisim_id IS NULL THEN
        INSERT INTO iletisim (telefon, mail, il, ilce, acik_adres) 
        VALUES (p_telefon, p_email, p_il, p_ilce, p_acik_adres) 
        RETURNING iletisim_id INTO v_iletisim_id;
    END IF;

    SELECT garanti_firma_id INTO p_out_garanti_firma_id 
    FROM garanti_firma 
    WHERE UPPER(TRIM(firma_adi)) = v_clean_g_firma;

    IF p_out_garanti_firma_id IS NULL THEN
        INSERT INTO garanti_firma (firma_adi, iletisim_id) 
        VALUES (v_clean_g_firma, v_iletisim_id) 
        RETURNING garanti_firma_id INTO p_out_garanti_firma_id;
    END IF;

    COMMIT;
END;
$$;


ALTER PROCEDURE "public"."sp_garanti_firmasi_kaydet"(IN "p_garanti_firma_adi" character varying, IN "p_telefon" character varying, IN "p_email" character varying, IN "p_il" character varying, IN "p_ilce" character varying, IN "p_acik_adres" character varying, INOUT "p_out_garanti_firma_id" integer) OWNER TO "postgres";


CREATE PROCEDURE "public"."sp_makine_temel_kaydet"(IN "p_firma_adi" character varying, IN "p_makine_tur_adi" character varying, IN "p_makine_ad" character varying, IN "p_makine_qr" character varying, IN "p_seri_no" character varying, IN "p_satin_alma_tarihi" "date", IN "p_satin_alma_maliyeti" numeric, IN "p_garanti_suresi" integer, IN "p_toplam_calisma_saati" integer, IN "p_risk_katsayisi" numeric, IN "p_servis_pin" integer, IN "p_teknik_ozellikler" "jsonb", IN "p_telefon" character varying DEFAULT NULL::character varying, IN "p_email" character varying DEFAULT NULL::character varying, IN "p_il" character varying DEFAULT NULL::character varying, IN "p_ilce" character varying DEFAULT NULL::character varying, IN "p_acik_adres" character varying DEFAULT NULL::character varying)
    LANGUAGE "plpgsql"
    AS $$
DECLARE
    v_firma_id INTEGER;
    v_m_tur_id INTEGER;
    v_makine_id INTEGER;
    v_garanti_firma_id INTEGER := NULL;
    v_garanti_suresi INTEGER := p_garanti_suresi;
    v_clean_firma VARCHAR := UPPER(TRIM(p_firma_adi));
    v_clean_tur VARCHAR := UPPER(TRIM(p_makine_tur_adi));
BEGIN
    -- 1. SAHİP FİRMA KONTROLÜ
    SELECT firma_id INTO v_firma_id FROM firma WHERE UPPER(TRIM(firma_adi)) = v_clean_firma;
    IF v_firma_id IS NULL THEN
        INSERT INTO firma (firma_adi) VALUES (v_clean_firma) RETURNING firma_id INTO v_firma_id;
    END IF;

    -- 2. MAKİNE TÜRÜ KONTROLÜ
    SELECT makine_tur_id INTO v_m_tur_id FROM makine_turu WHERE UPPER(TRIM(makine_tur_adi)) = v_clean_tur;
    IF v_m_tur_id IS NULL THEN
        INSERT INTO makine_turu (makine_tur_adi, risk_katsayisi) VALUES (v_clean_tur, p_risk_katsayisi) RETURNING makine_tur_id INTO v_m_tur_id;
    END IF;

    -- 3. ANA MAKİNE TABLOSUNA KAYIT
    INSERT INTO makine (
        firma_id, makine_tur_id, garanti_firma_id, 
        makine_qr, makine_adi, seri_no, 
        satin_alma_tarihi, satin_alma_maliyeti, 
        garanti_suresi, toplam_calisma_saati, 
        servis_pin, aktiflik_durumu
    )
    VALUES (
        v_firma_id, v_m_tur_id, v_garanti_firma_id, 
        p_makine_qr, p_makine_ad, p_seri_no, 
        p_satin_alma_tarihi, p_satin_alma_maliyeti, 
        v_garanti_suresi, p_toplam_calisma_saati, 
        p_servis_pin, true
    )
    RETURNING makine_id INTO v_makine_id;

    -- 4. MAKİNE ÖZELLİKLERİ TABLOSUNA KAYIT
    INSERT INTO makine_ozellikleri (makine_id, teknik_ozellikler, guncelleme_tarihi)
    VALUES (v_makine_id, p_teknik_ozellikler, CURRENT_TIMESTAMP);

    COMMIT;
    RAISE NOTICE 'İşlem Başarılı: Makine % kaydedildi.', p_makine_ad;
END;
$$;


ALTER PROCEDURE "public"."sp_makine_temel_kaydet"(IN "p_firma_adi" character varying, IN "p_makine_tur_adi" character varying, IN "p_makine_ad" character varying, IN "p_makine_qr" character varying, IN "p_seri_no" character varying, IN "p_satin_alma_tarihi" "date", IN "p_satin_alma_maliyeti" numeric, IN "p_garanti_suresi" integer, IN "p_toplam_calisma_saati" integer, IN "p_risk_katsayisi" numeric, IN "p_servis_pin" integer, IN "p_teknik_ozellikler" "jsonb", IN "p_telefon" character varying, IN "p_email" character varying, IN "p_il" character varying, IN "p_ilce" character varying, IN "p_acik_adres" character varying) OWNER TO "postgres";


CREATE PROCEDURE "public"."sp_parca_ekle"(IN "p_parca_adi" "text", IN "p_tahmini_omur_saati" numeric, IN "p_parca_maliyeti" integer, IN "p_stok_miktari" integer, IN "p_min_stok_seviyesi" integer, IN "p_tedarik_gun_suresi" integer, IN "p_kategori_adi" character varying, IN "p_tedarikci_firma_adi" character varying)
    LANGUAGE "plpgsql"
    AS $$
DECLARE
    v_clean_parca_adi text := UPPER(TRIM(p_parca_adi));
    v_clean_kategori_adi varchar := UPPER(TRIM(p_kategori_adi));
    v_clean_tedarikci_adi varchar := UPPER(TRIM(p_tedarikci_firma_adi));
    v_kategori_id integer;
    v_tedarikci_id integer;
    v_mevcut_parca_id integer;
BEGIN
    -- 1. Kategori Kontrolü (Yoksa oluştur)
    SELECT kategori_id INTO v_kategori_id FROM public.parca_kategori 
    WHERE UPPER(TRIM(kategori_adi)) = v_clean_kategori_adi;
    
    IF v_kategori_id IS NULL THEN
        INSERT INTO public.parca_kategori (kategori_adi) VALUES (v_clean_kategori_adi)
        RETURNING kategori_id INTO v_kategori_id;
    END IF;

    -- 2. Tedarikçi Kontrolü (Yoksa hata ver)
    SELECT tedarikci_id INTO v_tedarikci_id FROM public.tedarikci 
    WHERE UPPER(TRIM(firma_adi)) = v_clean_tedarikci_adi;
    
    IF v_tedarikci_id IS NULL THEN
        RAISE EXCEPTION 'HATA: "%" isimli tedarikçi sistemde kayıtlı değil!', v_clean_tedarikci_adi;
    END IF;

    -- 3. Parça Kontrolü (Varmı?)
    SELECT parca_id INTO v_mevcut_parca_id FROM public.parca 
    WHERE UPPER(TRIM(parca_adi)) = v_clean_parca_adi;

    IF v_mevcut_parca_id IS NOT NULL THEN
        -- EĞER PARÇA VARSA: Sadece stok miktarını güncelliyoruz
        UPDATE public.parca 
        SET stok_miktari = stok_miktari + p_stok_miktari
        WHERE parca_id = v_mevcut_parca_id;
        
        RAISE NOTICE 'Parça zaten mevcut. Stok % adet artırıldı. Güncel ID: %', p_stok_miktari, v_mevcut_parca_id;
    ELSE
        -- EĞER PARÇA YOKSA: Yeni kayıt oluşturuyoruz
        INSERT INTO public.parca (
            parca_adi, tahmini_omur_saati, parca_maliyeti, 
            tedarik_gun_suresi, kategori_id, tedarikci_id, stok_miktari, min_stok_seviyesi
        )
        VALUES (
            v_clean_parca_adi, p_tahmini_omur_saati, p_parca_maliyeti, 
            p_tedarik_gun_suresi, v_kategori_id, v_tedarikci_id, p_stok_miktari, p_min_stok_seviyesi
        ) RETURNING parca_id INTO v_mevcut_parca_id;

        RAISE NOTICE 'Yeni parça başarıyla eklendi. ID: %', v_mevcut_parca_id;
    END IF;

END;
$$;


ALTER PROCEDURE "public"."sp_parca_ekle"(IN "p_parca_adi" "text", IN "p_tahmini_omur_saati" numeric, IN "p_parca_maliyeti" integer, IN "p_stok_miktari" integer, IN "p_min_stok_seviyesi" integer, IN "p_tedarik_gun_suresi" integer, IN "p_kategori_adi" character varying, IN "p_tedarikci_firma_adi" character varying) OWNER TO "postgres";


CREATE PROCEDURE "public"."sp_tedarikci_ekle"(IN "p_firma_adi" character varying, IN "p_telefon" character varying, IN "p_mail" character varying, IN "p_il" character varying, IN "p_ilce" character varying, IN "p_acik_adres" "text", IN "p_vergi_no" character varying, IN "p_yetkili_kisi" character varying)
    LANGUAGE "plpgsql"
    AS $$
DECLARE
    v_iletisim_id integer;
    v_tedarikci_id integer;
    v_clean_firma text := UPPER(TRIM(p_firma_adi));
BEGIN
    SELECT iletisim_id INTO v_iletisim_id FROM public.iletisim WHERE telefon = p_telefon;

    IF v_iletisim_id IS NULL THEN
        INSERT INTO public.iletisim (telefon, mail, il, ilce, acik_adres)
        VALUES (p_telefon, p_mail, p_il, p_ilce, p_acik_adres)
        RETURNING iletisim_id INTO v_iletisim_id;
    END IF;

    INSERT INTO public.tedarikci (firma_adi, aktiflik, iletisim_id, vergi_no, yetkili_kisi, kayit_tarihi)
    VALUES (v_clean_firma, true, v_iletisim_id, p_vergi_no, p_yetkili_kisi, CURRENT_DATE)
    RETURNING tedarikci_id INTO v_tedarikci_id;

    RAISE NOTICE 'Yeni tedarikçi eklendi: % (ID: %)', v_clean_firma, v_tedarikci_id;
END;
$$;


ALTER PROCEDURE "public"."sp_tedarikci_ekle"(IN "p_firma_adi" character varying, IN "p_telefon" character varying, IN "p_mail" character varying, IN "p_il" character varying, IN "p_ilce" character varying, IN "p_acik_adres" "text", IN "p_vergi_no" character varying, IN "p_yetkili_kisi" character varying) OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."abonelik_tipi_abonelik_tip_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."abonelik_tipi_abonelik_tip_id_seq" OWNER TO "postgres";

SET default_tablespace = '';

SET default_table_access_method = "heap";


CREATE TABLE IF NOT EXISTS "public"."abonelik_tipi" (
    "abonelik_tip_id" integer DEFAULT "nextval"('"public"."abonelik_tipi_abonelik_tip_id_seq"'::"regclass") NOT NULL,
    "abonelik_adi" character varying(50) NOT NULL
);


ALTER TABLE "public"."abonelik_tipi" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."ai_ariza_tespit_tespit_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."ai_ariza_tespit_tespit_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."ai_ariza_tespit" (
    "tespit_id" integer DEFAULT "nextval"('"public"."ai_ariza_tespit_tespit_id_seq"'::"regclass") NOT NULL,
    "makine_id" integer NOT NULL,
    "form_id" integer NOT NULL,
    "madde_id" integer NOT NULL,
    "tahmin_edilen_ariza" character varying(200),
    "risk_skoru" numeric(5,2),
    "tespit_tarihi" timestamp(6) with time zone,
    "model_versiyon" character varying(100),
    "tahmini_durus_suresi" numeric(6,2),
    "tahmini_maliyet" numeric(12,2)
);


ALTER TABLE "public"."ai_ariza_tespit" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."ai_model_log_log_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."ai_model_log_log_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."ai_model_log" (
    "log_id" integer DEFAULT "nextval"('"public"."ai_model_log_log_id_seq"'::"regclass") NOT NULL,
    "makine_id" integer NOT NULL,
    "model_versiyon" character varying(100),
    "kullanilan_veri_sayisi" integer,
    "tahmin_risk" numeric(5,2),
    "tahmin_tarihi" timestamp(6) with time zone,
    "kullanici_id" integer NOT NULL,
    "form_id" integer
);


ALTER TABLE "public"."ai_model_log" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."ariza_kaydi_ariza_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."ariza_kaydi_ariza_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."ariza_kaydi" (
    "ariza_id" integer DEFAULT "nextval"('"public"."ariza_kaydi_ariza_id_seq"'::"regclass") NOT NULL,
    "makine_id" integer NOT NULL,
    "ariza_tespit_kaynagi" character varying(100) NOT NULL,
    "ariza_aciklama" "text",
    "baslangic_zamani" timestamp(6) with time zone,
    "bitis_zamani" timestamp(6) with time zone,
    "olusturma_tarihi" timestamp(6) with time zone,
    "ariza_tur_id" integer NOT NULL
);


ALTER TABLE "public"."ariza_kaydi" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."ariza_turu_ariza_tur_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."ariza_turu_ariza_tur_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."ariza_turu" (
    "ariza_tur_id" integer DEFAULT "nextval"('"public"."ariza_turu_ariza_tur_id_seq"'::"regclass") NOT NULL,
    "ariza_tur" character varying(150) NOT NULL,
    "makine_tur_id" integer
);


ALTER TABLE "public"."ariza_turu" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."arizayi_tetikleyen_form_tetik_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."arizayi_tetikleyen_form_tetik_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."arizayi_tetikleyen_form" (
    "tetik_id" integer DEFAULT "nextval"('"public"."arizayi_tetikleyen_form_tetik_id_seq"'::"regclass") NOT NULL,
    "ariza_id" integer NOT NULL,
    "form_id" integer NOT NULL,
    "madde_id" integer NOT NULL,
    "tetikleyici_deger" character varying(100),
    "sapma_orani" numeric(3,2),
    "ai_tespit_mi" boolean,
    "tespit_tarihi" timestamp(6) with time zone,
    "aciklama" "text"
);


ALTER TABLE "public"."arizayi_tetikleyen_form" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."bakim_kaydi_bakim_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."bakim_kaydi_bakim_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."bakim_kaydi" (
    "bakim_id" integer DEFAULT "nextval"('"public"."bakim_kaydi_bakim_id_seq"'::"regclass") NOT NULL,
    "makine_id" integer NOT NULL,
    "sorumlu_id" integer,
    "servis_firma_id" integer,
    "bakim_tarihi" timestamp(6) with time zone DEFAULT CURRENT_TIMESTAMP,
    "bakim_maliyet" numeric NOT NULL,
    "aciklama" "text",
    "ariza_id" integer,
    "bakim_tur_id" integer,
    "durus_suresi" numeric(15,2),
    "durum" character varying(50) DEFAULT 'BEKLEYEN'::character varying,
    "kullanici_id" integer,
    "servis_puan_id" integer
);


ALTER TABLE "public"."bakim_kaydi" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."bakim_turu_bakim_tur_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."bakim_turu_bakim_tur_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."bakim_turu" (
    "bakim_tur_id" integer DEFAULT "nextval"('"public"."bakim_turu_bakim_tur_id_seq"'::"regclass") NOT NULL,
    "bakim_tur_adi" character varying(55) NOT NULL
);


ALTER TABLE "public"."bakim_turu" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."durus_kaydi_durus_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."durus_kaydi_durus_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."durus_kaydi" (
    "durus_id" integer DEFAULT "nextval"('"public"."durus_kaydi_durus_id_seq"'::"regclass") NOT NULL,
    "makine_id" integer NOT NULL,
    "vardiya_tarihi" "date" NOT NULL,
    "baslangic_saati" timestamp(6) with time zone NOT NULL,
    "bitis_saati" timestamp(6) with time zone,
    "durus_sure_dk" integer,
    "durus_nedeni" character varying(255) NOT NULL,
    "olusturma_tarihi" timestamp(6) with time zone DEFAULT CURRENT_TIMESTAMP,
    "kullanici_id" integer
);


ALTER TABLE "public"."durus_kaydi" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."firma_firma_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."firma_firma_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."firma" (
    "firma_id" integer DEFAULT "nextval"('"public"."firma_firma_id_seq"'::"regclass") NOT NULL,
    "firma_adi" character varying(255) NOT NULL,
    "vergi_no" character varying(30),
    "aktif_mi" boolean,
    "abonelik_tip_id" integer,
    "iletisim_id" integer,
    "sektor_id" integer
);


ALTER TABLE "public"."firma" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."form_madde_cevap_cevap_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."form_madde_cevap_cevap_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."form_madde_cevap" (
    "cevap_id" integer DEFAULT "nextval"('"public"."form_madde_cevap_cevap_id_seq"'::"regclass") NOT NULL,
    "form_id" integer NOT NULL,
    "soru_referans_id" integer NOT NULL,
    "durum" character varying(100),
    "aciklama" "text",
    "girilen_deger" character varying(50)
);


ALTER TABLE "public"."form_madde_cevap" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."garanti_firma_garanti_firma_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."garanti_firma_garanti_firma_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."garanti_firma" (
    "garanti_firma_id" integer DEFAULT "nextval"('"public"."garanti_firma_garanti_firma_id_seq"'::"regclass") NOT NULL,
    "firma_adi" character varying(150),
    "iletisim_id" integer
);


ALTER TABLE "public"."garanti_firma" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."genel_sorular_genel_soru_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."genel_sorular_genel_soru_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."genel_sorular" (
    "genel_soru_id" integer DEFAULT "nextval"('"public"."genel_sorular_genel_soru_id_seq"'::"regclass") NOT NULL,
    "madde_adi" character varying(255),
    "teknik_parametre" character varying(200),
    "aktiflik" boolean,
    "kritiklik_durumu" boolean
);


ALTER TABLE "public"."genel_sorular" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."gunluk_kontrol_formu_form_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."gunluk_kontrol_formu_form_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."gunluk_kontrol_formu" (
    "form_id" integer DEFAULT "nextval"('"public"."gunluk_kontrol_formu_form_id_seq"'::"regclass") NOT NULL,
    "makine_id" integer NOT NULL,
    "kullanici_id" integer NOT NULL,
    "sablon_id" integer NOT NULL,
    "kontrol_tarihi" "date" NOT NULL,
    "genel_not" "text",
    "ai_on_risk_durumu" numeric(5,2)
);


ALTER TABLE "public"."gunluk_kontrol_formu" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."iletisim_iletisim_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."iletisim_iletisim_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."iletisim" (
    "iletisim_id" integer DEFAULT "nextval"('"public"."iletisim_iletisim_id_seq"'::"regclass") NOT NULL,
    "telefon" character varying(20),
    "mail" character varying(200),
    "il" character varying(50),
    "ilce" character varying(100),
    "acik_adres" "text"
);


ALTER TABLE "public"."iletisim" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."kontrol_maddesi_madde_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."kontrol_maddesi_madde_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."kontrol_maddesi" (
    "madde_id" integer DEFAULT "nextval"('"public"."kontrol_maddesi_madde_id_seq"'::"regclass") NOT NULL,
    "sablon_id" integer NOT NULL,
    "madde_adi" character varying(150),
    "teknik_parametre" character varying(150),
    "kritiklik_durumu" boolean
);


ALTER TABLE "public"."kontrol_maddesi" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."kontrol_sablonu_sablon_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."kontrol_sablonu_sablon_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."kontrol_sablonu" (
    "sablon_id" integer DEFAULT "nextval"('"public"."kontrol_sablonu_sablon_id_seq"'::"regclass") NOT NULL,
    "makine_tur_id" integer NOT NULL,
    "sablon_adi" character varying(150),
    "aciklama" "text",
    "aktiflik" boolean NOT NULL
);


ALTER TABLE "public"."kontrol_sablonu" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."kullanici_kullanici_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."kullanici_kullanici_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."kullanici" (
    "kullanici_id" integer DEFAULT "nextval"('"public"."kullanici_kullanici_id_seq"'::"regclass") NOT NULL,
    "firma_id" integer NOT NULL,
    "rol_id" integer NOT NULL,
    "ad" character varying(50) NOT NULL,
    "soyad" character varying(50) NOT NULL,
    "telefon" character varying(20) NOT NULL,
    "eposta" character varying(100),
    "sifre" character varying(255) NOT NULL,
    "aktiflik" boolean,
    "baslama_tarihi" "date",
    "kullanici_adi" character varying NOT NULL
);


ALTER TABLE "public"."kullanici" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."lokasyon_lokasyon_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."lokasyon_lokasyon_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."lokasyon" (
    "lokasyon_id" integer DEFAULT "nextval"('"public"."lokasyon_lokasyon_id_seq"'::"regclass") NOT NULL,
    "fabrika_alani" character varying(150) NOT NULL,
    "kat" character varying(5) NOT NULL,
    "x_koor" numeric NOT NULL,
    "y_koor" numeric NOT NULL,
    "guncelleme_tarihi" timestamp(6) with time zone,
    "firma_id" integer,
    "makine_id" integer
);


ALTER TABLE "public"."lokasyon" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."makine_makine_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."makine_makine_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."makine" (
    "makine_id" integer DEFAULT "nextval"('"public"."makine_makine_id_seq"'::"regclass") NOT NULL,
    "firma_id" integer NOT NULL,
    "makine_tur_id" integer NOT NULL,
    "makine_qr" character varying(100),
    "makine_adi" character varying(100),
    "satin_alma_tarihi" "date",
    "satin_alma_maliyeti" numeric(15,4),
    "aktiflik_durumu" boolean,
    "seri_no" character varying(150),
    "garanti_suresi" integer,
    "garanti_firma_id" integer,
    "servis_pin" integer,
    "toplam_calisma_saati" numeric(10,2) DEFAULT 0
);


ALTER TABLE "public"."makine" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."makine_kullanim_kullanim_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."makine_kullanim_kullanim_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."makine_kullanim" (
    "kullanim_id" integer DEFAULT "nextval"('"public"."makine_kullanim_kullanim_id_seq"'::"regclass") NOT NULL,
    "kullanici_id" integer NOT NULL,
    "makine_id" integer NOT NULL,
    "baslangic_zamani" timestamp(6) with time zone NOT NULL,
    "bitis_zamani" timestamp(6) with time zone NOT NULL,
    "gunluk_top_calisma_saati" bigint DEFAULT 0 NOT NULL
);


ALTER TABLE "public"."makine_kullanim" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."makine_ozellikleri_ozellik_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."makine_ozellikleri_ozellik_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."makine_ozellikleri" (
    "ozellik_id" integer DEFAULT "nextval"('"public"."makine_ozellikleri_ozellik_id_seq"'::"regclass") NOT NULL,
    "makine_id" integer NOT NULL,
    "teknik_ozellikler" "jsonb",
    "guncelleme_tarihi" timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE "public"."makine_ozellikleri" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."makine_turu_makine_tur_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."makine_turu_makine_tur_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."makine_turu" (
    "makine_tur_id" integer DEFAULT "nextval"('"public"."makine_turu_makine_tur_id_seq"'::"regclass") NOT NULL,
    "makine_tur_adi" character varying(50) NOT NULL,
    "risk_katsayisi" numeric(5,2),
    "periyodik_bakim_saati" integer,
    "saatlik_durus_maliyeti" double precision DEFAULT 0
);


ALTER TABLE "public"."makine_turu" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."oee_raporlari_rapor_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."oee_raporlari_rapor_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."oee_raporlari" (
    "rapor_id" integer DEFAULT "nextval"('"public"."oee_raporlari_rapor_id_seq"'::"regclass") NOT NULL,
    "makine_id" integer,
    "tarih" "date" DEFAULT CURRENT_DATE,
    "kullanilabilirlik_orani" double precision,
    "performans_orani" double precision,
    "kalite_orani" double precision,
    "oee_skoru" double precision
);


ALTER TABLE "public"."oee_raporlari" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."parca_parca_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."parca_parca_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."parca" (
    "parca_id" integer DEFAULT "nextval"('"public"."parca_parca_id_seq"'::"regclass") NOT NULL,
    "parca_adi" character varying(100) NOT NULL,
    "tahmini_omur_saati" numeric(8,2) NOT NULL,
    "parca_maliyeti" integer NOT NULL,
    "tedarik_gun_suresi" integer NOT NULL,
    "kategori_id" integer,
    "tedarikci_id" integer NOT NULL,
    "stok_miktari" integer,
    "min_stok_seviyesi" integer
);


ALTER TABLE "public"."parca" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."parca_degisim_parca_degisim_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."parca_degisim_parca_degisim_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."parca_degisim" (
    "parca_degisim_id" integer DEFAULT "nextval"('"public"."parca_degisim_parca_degisim_id_seq"'::"regclass") NOT NULL,
    "bakim_id" integer NOT NULL,
    "parca_id" integer,
    "adet" integer,
    "bakim_kaydi_id" integer
);


ALTER TABLE "public"."parca_degisim" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."parca_kategori_kategori_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."parca_kategori_kategori_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."parca_kategori" (
    "kategori_id" integer DEFAULT "nextval"('"public"."parca_kategori_kategori_id_seq"'::"regclass") NOT NULL,
    "kategori_adi" character varying(155)
);


ALTER TABLE "public"."parca_kategori" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."parca_stok_hareketleri_hareket_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."parca_stok_hareketleri_hareket_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."parca_stok_hareketleri" (
    "hareket_id" integer DEFAULT "nextval"('"public"."parca_stok_hareketleri_hareket_id_seq"'::"regclass") NOT NULL,
    "parca_id" integer,
    "eklenen_miktar" integer,
    "islem_tarihi" timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE "public"."parca_stok_hareketleri" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."risk_skoru_risk_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."risk_skoru_risk_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."risk_skoru" (
    "risk_id" integer DEFAULT "nextval"('"public"."risk_skoru_risk_id_seq"'::"regclass") NOT NULL,
    "makine_id" integer NOT NULL,
    "risk_skoru" numeric(5,2),
    "risk_seviyesi" "public"."du_ort_yuk" NOT NULL,
    "hesaplama_tarihi" timestamp(6) with time zone
);


ALTER TABLE "public"."risk_skoru" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."rol_rol_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."rol_rol_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."rol" (
    "rol_id" integer DEFAULT "nextval"('"public"."rol_rol_id_seq"'::"regclass") NOT NULL,
    "rol_adi" character varying NOT NULL
);


ALTER TABLE "public"."rol" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."sektor_sektor_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."sektor_sektor_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."sektor" (
    "sektor_id" integer DEFAULT "nextval"('"public"."sektor_sektor_id_seq"'::"regclass") NOT NULL,
    "sektor_adi" character varying(150) NOT NULL
);


ALTER TABLE "public"."sektor" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."servis_firma_servis_firma_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."servis_firma_servis_firma_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."servis_firma" (
    "servis_firma_id" integer DEFAULT "nextval"('"public"."servis_firma_servis_firma_id_seq"'::"regclass") NOT NULL,
    "firma_adi" character varying(100) NOT NULL,
    "aktiflik" boolean NOT NULL,
    "iletisim_id" integer
);


ALTER TABLE "public"."servis_firma" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."servis_firma_uzmanlik" (
    "servis_firma_id" integer NOT NULL,
    "uzmanlik_adi" character varying NOT NULL
);


ALTER TABLE "public"."servis_firma_uzmanlik" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."servis_puan_puan_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."servis_puan_puan_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."servis_puan" (
    "puan_id" integer DEFAULT "nextval"('"public"."servis_puan_puan_id_seq"'::"regclass") NOT NULL,
    "servis_firma_id" integer NOT NULL,
    "puanlayan_kullanici_id" integer NOT NULL,
    "puan" integer NOT NULL,
    "yorum" "text",
    "tarih" "date",
    "bakim_id" integer
);


ALTER TABLE "public"."servis_puan" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."servis_sorumlusu_sorumlu_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."servis_sorumlusu_sorumlu_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."servis_sorumlusu" (
    "sorumlu_id" integer DEFAULT "nextval"('"public"."servis_sorumlusu_sorumlu_id_seq"'::"regclass") NOT NULL,
    "servis_firma_id" integer NOT NULL,
    "ad" character varying(55) NOT NULL,
    "soyad" character varying(55) NOT NULL,
    "telefon" character varying(20) NOT NULL,
    "aktiflik" boolean,
    "unvan" character varying,
    "sorumlu_adi" character varying(100)
);


ALTER TABLE "public"."servis_sorumlusu" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."tedarikci_tedarikci_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."tedarikci_tedarikci_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."tedarikci" (
    "tedarikci_id" integer DEFAULT "nextval"('"public"."tedarikci_tedarikci_id_seq"'::"regclass") NOT NULL,
    "firma_adi" character varying(200) NOT NULL,
    "aktiflik" boolean NOT NULL,
    "guvenilirlik_skoru" numeric(5,2),
    "vergi_no" character varying(155),
    "yetkili_kisi" character varying(100),
    "kayit_tarihi" timestamp(6) with time zone,
    "iletisim_id" integer
);


ALTER TABLE "public"."tedarikci" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."tedarikci_parca_tedarikci_parca_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."tedarikci_parca_tedarikci_parca_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."tedarikci_parca" (
    "tedarikci_parca_id" integer DEFAULT "nextval"('"public"."tedarikci_parca_tedarikci_parca_id_seq"'::"regclass") NOT NULL,
    "tedarik_id" integer NOT NULL,
    "parca_id" integer NOT NULL,
    "tedarik_maliyeti" numeric(15,3) NOT NULL
);


ALTER TABLE "public"."tedarikci_parca" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."tedarikci_puan_puan_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."tedarikci_puan_puan_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."tedarikci_puan" (
    "puan_id" integer DEFAULT "nextval"('"public"."tedarikci_puan_puan_id_seq"'::"regclass") NOT NULL,
    "tedarikci_id" integer NOT NULL,
    "puanlayan_kullanici_id" integer NOT NULL,
    "puan" integer,
    "yorum" "text",
    "tarih" "date"
);


ALTER TABLE "public"."tedarikci_puan" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."uretim_kaydi_uretim_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."uretim_kaydi_uretim_id_seq" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."uretim_kaydi" (
    "uretim_id" integer DEFAULT "nextval"('"public"."uretim_kaydi_uretim_id_seq"'::"regclass") NOT NULL,
    "makine_id" integer NOT NULL,
    "vardiya_tarihi" "date" NOT NULL,
    "vardiya_turu" character varying(20),
    "planlanan_sure_dk" integer NOT NULL,
    "fiili_sure_dk" integer NOT NULL,
    "durus_sure_dk" integer DEFAULT 0,
    "teorik_uretim" integer NOT NULL,
    "gercek_uretim" integer NOT NULL,
    "hatali_uretim" integer DEFAULT 0,
    "olusturma_tarihi" timestamp(6) with time zone DEFAULT CURRENT_TIMESTAMP,
    "kullanici_id" integer
);


ALTER TABLE "public"."uretim_kaydi" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."v_dashboard_bakim_rapor" AS
 SELECT "m"."makine_adi" AS "makine adı",
    "ak"."olusturma_tarihi" AS "Arıza Kaydı Giriş Tarihi",
    "bk"."bakim_tarihi" AS "Makine Bakımı Tamamlanan Tarih",
    "bk"."durus_suresi" AS "duruş süresi saat",
    "bt"."bakim_tur_adi" AS "Bakım Türü",
    "bk"."bakim_maliyet" AS "Bakım Maliyeti",
    NULLIF("bk"."aciklama", 'Açıklama yapılmadı!'::"text") AS "Açıklama",
    ((("ss"."ad")::"text" || ' '::"text") || ("ss"."soyad")::"text") AS "Servis Sorumlusu Ad/Soyad",
    "ss"."telefon" AS "servis sorumlusu telefon",
    "ss"."unvan" AS "servis sorumlusu unvan",
    ( SELECT "avg"("sp"."puan") AS "avg"
           FROM "public"."servis_puan" "sp"
          WHERE ("sp"."servis_firma_id" = "sf"."servis_firma_id")) AS "Servis Firma Değerlendirme",
        CASE
            WHEN ("m"."garanti_firma_id" = "sf"."servis_firma_id") THEN ( SELECT "gf"."firma_adi"
               FROM "public"."garanti_firma" "gf"
              WHERE ("gf"."garanti_firma_id" = "m"."garanti_firma_id"))
            ELSE "sf"."firma_adi"
        END AS "Servis Firması Adı",
    "t"."firma_adi" AS "Tedarikçi Firma Adı",
    "p"."parca_adi" AS "parça adı",
    "p"."parca_maliyeti" AS "Parça Maliyeti",
    "pk"."kategori_adi" AS "Parça Kategorisi",
    "p"."tahmini_omur_saati" AS "Parçanın Tahmini Ömrü",
    "p"."tedarik_gun_suresi" AS "Parça Tedarik Süresi"
   FROM ((((((((("public"."bakim_kaydi" "bk"
     JOIN "public"."makine" "m" ON (("bk"."makine_id" = "m"."makine_id")))
     LEFT JOIN "public"."bakim_turu" "bt" ON (("bk"."bakim_tur_id" = "bt"."bakim_tur_id")))
     LEFT JOIN "public"."servis_sorumlusu" "ss" ON (("bk"."sorumlu_id" = "ss"."sorumlu_id")))
     LEFT JOIN "public"."servis_firma" "sf" ON (("bk"."servis_firma_id" = "sf"."servis_firma_id")))
     LEFT JOIN "public"."ariza_kaydi" "ak" ON (("bk"."ariza_id" = "ak"."ariza_id")))
     LEFT JOIN "public"."parca_degisim" "pd" ON (("bk"."bakim_id" = "pd"."bakim_id")))
     LEFT JOIN "public"."parca" "p" ON (("pd"."parca_id" = "p"."parca_id")))
     LEFT JOIN "public"."tedarikci" "t" ON (("t"."tedarikci_id" = "p"."tedarikci_id")))
     LEFT JOIN "public"."parca_kategori" "pk" ON (("p"."kategori_id" = "pk"."kategori_id")));


ALTER VIEW "public"."v_dashboard_bakim_rapor" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."v_parca_detay_listesi" AS
 SELECT "p"."parca_adi" AS "PARÇA ADI",
    "p"."stok_miktari" AS "PARÇA ADETİ",
    "p"."min_stok_seviyesi" AS "MİN PARÇA SEVİYESİ",
    "p"."parca_maliyeti" AS "PARCA MALİYETİ",
    "p"."tedarik_gun_suresi" AS "PARCA TEDARİK SÜRESİ",
    "pk"."kategori_adi" AS "PARCA KATEGORİ ADI",
    "t"."firma_adi" AS "TEDARİKCİ FİRMA",
    "t"."yetkili_kisi" AS "TEDARİKCİ FİRMA YETKİLİSİ",
    "t"."vergi_no" AS "TEDARİKCİ FİRMA VERGİ NO",
    "t"."aktiflik" AS "AKTİFLİK",
    "i"."telefon" AS "FİRMA TELEFON",
    "i"."mail" AS "FİRMA MAİL",
    ((("i"."il")::"text" || ' / '::"text") || ("i"."ilce")::"text") AS "İL/İLCE",
    "i"."acik_adres" AS "AÇIK ADRES"
   FROM ((("public"."parca" "p"
     LEFT JOIN "public"."parca_kategori" "pk" ON (("p"."kategori_id" = "pk"."kategori_id")))
     LEFT JOIN "public"."tedarikci" "t" ON (("p"."tedarikci_id" = "t"."tedarikci_id")))
     LEFT JOIN "public"."iletisim" "i" ON (("t"."iletisim_id" = "i"."iletisim_id")))
  ORDER BY "p"."parca_id" DESC;


ALTER VIEW "public"."v_parca_detay_listesi" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."vardiya_saatleri" (
    "vardiya_id" integer NOT NULL,
    "vardiya_adi" character varying(50) NOT NULL,
    "baslangic_saati" character varying(5) NOT NULL,
    "bitis_saati" character varying(5) NOT NULL,
    "guncelleme_tarihi" timestamp(6) with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


ALTER TABLE "public"."vardiya_saatleri" OWNER TO "postgres";


CREATE SEQUENCE IF NOT EXISTS "public"."vardiya_saatleri_vardiya_id_seq"
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE "public"."vardiya_saatleri_vardiya_id_seq" OWNER TO "postgres";


ALTER SEQUENCE "public"."vardiya_saatleri_vardiya_id_seq" OWNED BY "public"."vardiya_saatleri"."vardiya_id";



CREATE OR REPLACE VIEW "public"."view_dashboard_bakim_bekleyenler" AS
 SELECT "m"."makine_adi" AS "makine adı",
    "ak"."olusturma_tarihi" AS "Arıza Kaydı Giriş Tarihi",
    "ak"."ariza_tespit_kaynagi" AS "Arıza Tespit Kaynağı",
    "att"."ariza_tur" AS "Arıza Türü",
    "l"."kat" AS "Kaçıncı Katta",
    "l"."fabrika_alani" AS "Arızalı Makine Alanı",
    "rs"."risk_skoru" AS "Risk Skoru",
        CASE
            WHEN ("rs"."risk_skoru" >= (75)::numeric) THEN 'KRİTİK'::"text"
            WHEN ("rs"."risk_skoru" >= (50)::numeric) THEN 'ORTA'::"text"
            ELSE 'NORMAL'::"text"
        END AS "Aciliyet Durumu"
   FROM (((("public"."ariza_kaydi" "ak"
     JOIN "public"."makine" "m" ON (("ak"."makine_id" = "m"."makine_id")))
     JOIN "public"."ariza_turu" "att" ON (("ak"."ariza_tur_id" = "att"."ariza_tur_id")))
     JOIN "public"."risk_skoru" "rs" ON (("m"."makine_id" = "rs"."makine_id")))
     LEFT JOIN "public"."lokasyon" "l" ON (("m"."makine_id" = "l"."makine_id")))
  WHERE ("ak"."bitis_zamani" IS NULL)
  ORDER BY "rs"."risk_skoru" DESC;


ALTER VIEW "public"."view_dashboard_bakim_bekleyenler" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."view_dashboard_kritik_uyarilar" AS
 SELECT "m"."makine_id",
    "m"."makine_adi" AS "makine_ad",
    'YÜKSEK RİSK'::"text" AS "uyari_tipi",
    ("rs"."risk_skoru")::"text" AS "deger",
    'Makine risk seviyesi kritik eşiği (80+) aştı.'::"text" AS "mesaj",
    "rs"."hesaplama_tarihi" AS "tarih",
    1 AS "oncelik_sirasi"
   FROM ("public"."makine" "m"
     JOIN "public"."risk_skoru" "rs" ON (("m"."makine_id" = "rs"."makine_id")))
  WHERE ("rs"."risk_skoru" >= (80)::numeric)
UNION ALL
 SELECT "m"."makine_id",
    "m"."makine_adi" AS "makine_ad",
    'AI TAHMİNİ'::"text" AS "uyari_tipi",
    ("ai"."tahmini_durus_suresi" || ' Saat'::"text") AS "deger",
    'Yapay zeka yakın zamanda uzun süreli duruş öngörüyor.'::"text" AS "mesaj",
    "ai"."tespit_tarihi" AS "tarih",
    2 AS "oncelik_sirasi"
   FROM ("public"."makine" "m"
     JOIN "public"."ai_ariza_tespit" "ai" ON (("m"."makine_id" = "ai"."makine_id")))
  WHERE ("ai"."tahmini_durus_suresi" > (4)::numeric)
UNION ALL
 SELECT "m"."makine_id",
    "m"."makine_adi" AS "makine_ad",
    'KRİTİK ARIZA'::"text" AS "uyari_tipi",
    "ak"."ariza_tespit_kaynagi" AS "deger",
    'Henüz bitiş zamanı girilmemiş aktif arıza kaydı mevcut.'::"text" AS "mesaj",
    "ak"."baslangic_zamani" AS "tarih",
    1 AS "oncelik_sirasi"
   FROM ("public"."makine" "m"
     JOIN "public"."ariza_kaydi" "ak" ON (("m"."makine_id" = "ak"."makine_id")))
  WHERE ("ak"."bitis_zamani" IS NULL)
  ORDER BY 7, 6 DESC;


ALTER VIEW "public"."view_dashboard_kritik_uyarilar" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."view_dashboard_makine_masraf_detayli" AS
 SELECT "m"."makine_id",
    "m"."makine_adi" AS "makine_ad",
    "bt"."bakim_tur_adi",
    "bk"."bakim_maliyet",
    "p"."parca_maliyeti",
    ("bk"."bakim_maliyet" + COALESCE(("p"."parca_maliyeti")::numeric, (0)::numeric)) AS "genel_toplam_maliyet"
   FROM (((("public"."makine" "m"
     LEFT JOIN "public"."bakim_kaydi" "bk" ON (("m"."makine_id" = "bk"."makine_id")))
     LEFT JOIN "public"."bakim_turu" "bt" ON (("bk"."bakim_tur_id" = "bt"."bakim_tur_id")))
     LEFT JOIN "public"."parca_degisim" "pd" ON (("bk"."bakim_id" = "pd"."bakim_id")))
     LEFT JOIN "public"."parca" "p" ON (("pd"."parca_id" = "p"."parca_id")))
  ORDER BY "m"."makine_id", 'detay'::"text" DESC, "bk"."bakim_id", "pd"."parca_degisim_id";


ALTER VIEW "public"."view_dashboard_makine_masraf_detayli" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."view_dashboard_masraf_analizi" AS
 WITH "bakim_toplam" AS (
         SELECT "bakim_kaydi"."makine_id",
            COALESCE("sum"("bakim_kaydi"."bakim_maliyet"), (0)::numeric) AS "toplam_bakim_maliyeti"
           FROM "public"."bakim_kaydi"
          GROUP BY "bakim_kaydi"."makine_id"
        ), "parca_toplam" AS (
         SELECT "bk"."makine_id",
            COALESCE(("sum"("p"."parca_maliyeti"))::numeric, (0)::numeric) AS "toplam_parca_maliyeti"
           FROM (("public"."parca" "p"
             JOIN "public"."parca_degisim" "pd" ON (("p"."parca_id" = "pd"."parca_id")))
             JOIN "public"."bakim_kaydi" "bk" ON (("pd"."bakim_id" = "bk"."bakim_id")))
          GROUP BY "bk"."makine_id"
        )
 SELECT "m"."makine_id",
    "m"."makine_adi" AS "makine_ad",
    COALESCE("bt"."toplam_bakim_maliyeti", (0)::numeric) AS "toplam_bakim_maliyeti",
    COALESCE("pt"."toplam_parca_maliyeti", (0)::numeric) AS "toplam_parca_maliyeti",
    (COALESCE("bt"."toplam_bakim_maliyeti", (0)::numeric) + COALESCE("pt"."toplam_parca_maliyeti", (0)::numeric)) AS "genel_toplam_maliyet"
   FROM (("public"."makine" "m"
     LEFT JOIN "bakim_toplam" "bt" ON (("m"."makine_id" = "bt"."makine_id")))
     LEFT JOIN "parca_toplam" "pt" ON (("m"."makine_id" = "pt"."makine_id")));


ALTER VIEW "public"."view_dashboard_masraf_analizi" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."view_garanti_firmalari" AS
 SELECT "gf"."firma_adi" AS "Garanti Firması Adı",
    "i"."telefon" AS "Telefon",
    "i"."mail" AS "E-posta",
    "i"."il" AS "İl",
    "i"."ilce" AS "İlçe",
    "i"."acik_adres" AS "Açık Adres"
   FROM ("public"."garanti_firma" "gf"
     LEFT JOIN "public"."iletisim" "i" ON (("gf"."iletisim_id" = "i"."iletisim_id")));


ALTER VIEW "public"."view_garanti_firmalari" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."view_makineler" AS
 SELECT "m"."makine_adi" AS "Makine Adı",
    "m"."makine_qr" AS "QR Kod",
    "m"."seri_no" AS "Seri No",
    "m"."aktiflik_durumu" AS "Aktiflik",
    "f"."firma_adi" AS "Müşteri / Sahip Firma",
    "mt"."makine_tur_adi" AS "Makine Türü",
    "mt"."risk_katsayisi" AS "Risk Katsayısı",
    "m"."satin_alma_maliyeti" AS "Maliyet",
    "m"."garanti_suresi" AS "Garanti Süresi",
    "mo"."teknik_ozellikler" AS "Teknik Özellikler (JSON)"
   FROM ((("public"."makine" "m"
     LEFT JOIN "public"."firma" "f" ON (("m"."firma_id" = "f"."firma_id")))
     LEFT JOIN "public"."makine_turu" "mt" ON (("m"."makine_tur_id" = "mt"."makine_tur_id")))
     LEFT JOIN "public"."makine_ozellikleri" "mo" ON (("m"."makine_id" = "mo"."makine_id")));


ALTER VIEW "public"."view_makineler" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."view_operator_makine_ozeti" AS
 SELECT "mk"."kullanici_id",
    "mk"."makine_id",
    "rs"."risk_skoru",
    "mk"."baslangic_zamani",
    "mk"."bitis_zamani",
    "gkf"."ai_on_risk_durumu" AS "formdaki_risk_degeri"
   FROM ((("public"."makine_kullanim" "mk"
     JOIN "public"."makine" "m" ON (("mk"."makine_id" = "m"."makine_id")))
     JOIN "public"."risk_skoru" "rs" ON (("mk"."makine_id" = "rs"."makine_id")))
     LEFT JOIN "public"."gunluk_kontrol_formu" "gkf" ON ((("mk"."kullanici_id" = "gkf"."kullanici_id") AND ("mk"."makine_id" = "gkf"."makine_id"))))
  ORDER BY "mk"."baslangic_zamani" DESC;


ALTER VIEW "public"."view_operator_makine_ozeti" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."view_teknisyen_bakim_ozeti" AS
 SELECT "t"."sorumlu_id" AS "teknisyen_id",
    "concat"("left"(("t"."ad")::"text", 1), '*** ', "left"(("t"."soyad")::"text", 1), '***') AS "teknisyen_ad_maskeli",
    "m"."makine_adi" AS "makine_ad",
    "bt"."bakim_tur_adi",
    "bk"."bakim_tarihi",
    "bk"."durus_suresi",
    "bk"."bakim_maliyet"
   FROM ((("public"."servis_sorumlusu" "t"
     JOIN "public"."bakim_kaydi" "bk" ON (("t"."sorumlu_id" = "bk"."sorumlu_id")))
     JOIN "public"."bakim_turu" "bt" ON (("bk"."bakim_tur_id" = "bt"."bakim_tur_id")))
     JOIN "public"."makine" "m" ON (("bk"."makine_id" = "m"."makine_id")))
  WHERE ("t"."aktiflik" = true);


ALTER VIEW "public"."view_teknisyen_bakim_ozeti" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."vw_parca_alim_gecmisi" AS
 SELECT "p"."parca_adi",
    "k"."kategori_adi",
    "sh"."islem_tarihi" AS "stok_giris_tarihi",
    "sh"."eklenen_miktar" AS "girilen_adet"
   FROM (("public"."parca_stok_hareketleri" "sh"
     JOIN "public"."parca" "p" ON (("sh"."parca_id" = "p"."parca_id")))
     JOIN "public"."parca_kategori" "k" ON (("p"."kategori_id" = "k"."kategori_id")))
  ORDER BY "sh"."islem_tarihi" DESC;


ALTER VIEW "public"."vw_parca_alim_gecmisi" OWNER TO "postgres";


ALTER TABLE ONLY "public"."vardiya_saatleri" ALTER COLUMN "vardiya_id" SET DEFAULT "nextval"('"public"."vardiya_saatleri_vardiya_id_seq"'::"regclass");



ALTER TABLE ONLY "public"."abonelik_tipi"
    ADD CONSTRAINT "abonelik_tipi_pkey" PRIMARY KEY ("abonelik_tip_id");



ALTER TABLE ONLY "public"."ai_ariza_tespit"
    ADD CONSTRAINT "ai_ariza_tespit_pkey" PRIMARY KEY ("tespit_id");



ALTER TABLE ONLY "public"."ai_model_log"
    ADD CONSTRAINT "ai_model_log_pkey" PRIMARY KEY ("log_id");



ALTER TABLE ONLY "public"."ariza_kaydi"
    ADD CONSTRAINT "ariza_kaydi_pkey" PRIMARY KEY ("ariza_id");



ALTER TABLE ONLY "public"."ariza_turu"
    ADD CONSTRAINT "ariza_turu_pkey" PRIMARY KEY ("ariza_tur_id");



ALTER TABLE ONLY "public"."arizayi_tetikleyen_form"
    ADD CONSTRAINT "arizayi_tetikleyen_form_pkey" PRIMARY KEY ("tetik_id");



ALTER TABLE ONLY "public"."bakim_kaydi"
    ADD CONSTRAINT "bakim_kaydi_pkey" PRIMARY KEY ("bakim_id");



ALTER TABLE ONLY "public"."bakim_turu"
    ADD CONSTRAINT "bakim_turu_pkey" PRIMARY KEY ("bakim_tur_id");



ALTER TABLE ONLY "public"."durus_kaydi"
    ADD CONSTRAINT "durus_kaydi_pkey" PRIMARY KEY ("durus_id");



ALTER TABLE ONLY "public"."firma"
    ADD CONSTRAINT "firma_pkey" PRIMARY KEY ("firma_id");



ALTER TABLE ONLY "public"."form_madde_cevap"
    ADD CONSTRAINT "form_madde_cevap_pkey" PRIMARY KEY ("cevap_id");



ALTER TABLE ONLY "public"."garanti_firma"
    ADD CONSTRAINT "garanti_firma_pkey" PRIMARY KEY ("garanti_firma_id");



ALTER TABLE ONLY "public"."genel_sorular"
    ADD CONSTRAINT "genel_sorular_pkey" PRIMARY KEY ("genel_soru_id");



ALTER TABLE ONLY "public"."gunluk_kontrol_formu"
    ADD CONSTRAINT "gunluk_kontrol_formu_pkey" PRIMARY KEY ("form_id");



ALTER TABLE ONLY "public"."iletisim"
    ADD CONSTRAINT "iletisim_pkey" PRIMARY KEY ("iletisim_id");



ALTER TABLE ONLY "public"."kontrol_maddesi"
    ADD CONSTRAINT "kontrol_maddesi_pkey" PRIMARY KEY ("madde_id");



ALTER TABLE ONLY "public"."kontrol_sablonu"
    ADD CONSTRAINT "kontrol_sablonu_pkey" PRIMARY KEY ("sablon_id");



ALTER TABLE ONLY "public"."kullanici"
    ADD CONSTRAINT "kullanici_adi" UNIQUE ("kullanici_adi");



ALTER TABLE ONLY "public"."kullanici"
    ADD CONSTRAINT "kullanici_pkey" PRIMARY KEY ("kullanici_id");



ALTER TABLE ONLY "public"."lokasyon"
    ADD CONSTRAINT "lokasyon_pkey" PRIMARY KEY ("lokasyon_id");



ALTER TABLE ONLY "public"."makine_ozellikleri"
    ADD CONSTRAINT "makine_ozellikleri_pkey" PRIMARY KEY ("ozellik_id");



ALTER TABLE ONLY "public"."makine"
    ADD CONSTRAINT "makine_pkey" PRIMARY KEY ("makine_id");



ALTER TABLE ONLY "public"."makine_turu"
    ADD CONSTRAINT "makine_turu_pkey" PRIMARY KEY ("makine_tur_id");



ALTER TABLE ONLY "public"."oee_raporlari"
    ADD CONSTRAINT "oee_raporlari_makine_id_tarih_key" UNIQUE ("makine_id", "tarih");



ALTER TABLE ONLY "public"."oee_raporlari"
    ADD CONSTRAINT "oee_raporlari_pkey" PRIMARY KEY ("rapor_id");



ALTER TABLE ONLY "public"."makine_kullanim"
    ADD CONSTRAINT "operator_makine_pkey" PRIMARY KEY ("kullanim_id");



ALTER TABLE ONLY "public"."parca_degisim"
    ADD CONSTRAINT "parca_degisim_pkey" PRIMARY KEY ("parca_degisim_id");



ALTER TABLE ONLY "public"."parca_kategori"
    ADD CONSTRAINT "parca_kategori_pkey" PRIMARY KEY ("kategori_id");



ALTER TABLE ONLY "public"."parca"
    ADD CONSTRAINT "parca_pkey" PRIMARY KEY ("parca_id");



ALTER TABLE ONLY "public"."parca_stok_hareketleri"
    ADD CONSTRAINT "parca_stok_hareketleri_pkey" PRIMARY KEY ("hareket_id");



ALTER TABLE ONLY "public"."risk_skoru"
    ADD CONSTRAINT "risk_skoru_pkey" PRIMARY KEY ("risk_id");



ALTER TABLE ONLY "public"."rol"
    ADD CONSTRAINT "rol_pkey" PRIMARY KEY ("rol_id");



ALTER TABLE ONLY "public"."sektor"
    ADD CONSTRAINT "sektor_pkey" PRIMARY KEY ("sektor_id");



ALTER TABLE ONLY "public"."servis_firma"
    ADD CONSTRAINT "servis_firma_pkey" PRIMARY KEY ("servis_firma_id");



ALTER TABLE ONLY "public"."servis_firma_uzmanlik"
    ADD CONSTRAINT "servis_firma_uzmanlik_pkey" PRIMARY KEY ("servis_firma_id");



ALTER TABLE ONLY "public"."servis_puan"
    ADD CONSTRAINT "servis_puan_pkey" PRIMARY KEY ("puan_id");



ALTER TABLE ONLY "public"."servis_sorumlusu"
    ADD CONSTRAINT "servis_sorumlusu_pkey" PRIMARY KEY ("sorumlu_id");



ALTER TABLE ONLY "public"."tedarikci_puan"
    ADD CONSTRAINT "tedarakci_puan_pkey" PRIMARY KEY ("puan_id");



ALTER TABLE ONLY "public"."tedarikci_parca"
    ADD CONSTRAINT "tedarikci_parca_pkey" PRIMARY KEY ("tedarikci_parca_id");



ALTER TABLE ONLY "public"."tedarikci"
    ADD CONSTRAINT "tedarikci_pkey" PRIMARY KEY ("tedarikci_id");



ALTER TABLE ONLY "public"."uretim_kaydi"
    ADD CONSTRAINT "uretim_kaydi_pkey" PRIMARY KEY ("uretim_id");



ALTER TABLE ONLY "public"."vardiya_saatleri"
    ADD CONSTRAINT "vardiya_saatleri_pkey" PRIMARY KEY ("vardiya_id");



CREATE INDEX "idx_ariza_tarih" ON "public"."ariza_kaydi" USING "btree" ("baslangic_zamani");



CREATE INDEX "idx_bakim_makine" ON "public"."bakim_kaydi" USING "btree" ("makine_id");



CREATE INDEX "idx_bakim_servis" ON "public"."bakim_kaydi" USING "btree" ("servis_firma_id");



CREATE INDEX "idx_bakim_teknisyen" ON "public"."bakim_kaydi" USING "btree" ("sorumlu_id");



CREATE INDEX "idx_cevap_form" ON "public"."form_madde_cevap" USING "btree" ("form_id");



CREATE INDEX "idx_cevap_madde" ON "public"."form_madde_cevap" USING "btree" ("soru_referans_id");



CREATE INDEX "idx_degisim_bakim" ON "public"."parca_degisim" USING "btree" ("bakim_id");



CREATE INDEX "idx_durus_makine" ON "public"."durus_kaydi" USING "btree" ("makine_id");



CREATE INDEX "idx_durus_makine_tarih" ON "public"."durus_kaydi" USING "btree" ("makine_id", "vardiya_tarihi");



CREATE INDEX "idx_durus_tarih" ON "public"."durus_kaydi" USING "btree" ("vardiya_tarihi");



CREATE INDEX "idx_kontrol_madde" ON "public"."kontrol_maddesi" USING "btree" ("madde_id");



CREATE INDEX "idx_kontrol_sablon" ON "public"."kontrol_maddesi" USING "btree" ("sablon_id");



CREATE INDEX "idx_kullanici_adi" ON "public"."kullanici" USING "btree" ("kullanici_adi");



CREATE UNIQUE INDEX "idx_kullanici_eposta" ON "public"."kullanici" USING "btree" ("eposta");



CREATE INDEX "idx_kullanici_firma_id" ON "public"."kullanici" USING "btree" ("firma_id");



CREATE INDEX "idx_kullanici_rol_id" ON "public"."kullanici" USING "btree" ("rol_id");



CREATE INDEX "idx_m_ariza" ON "public"."ariza_kaydi" USING "btree" ("makine_id");



CREATE INDEX "idx_m_qr" ON "public"."makine" USING "btree" ("makine_qr");



CREATE INDEX "idx_makine_firma" ON "public"."makine" USING "btree" ("firma_id");



CREATE INDEX "idx_makine_id" ON "public"."gunluk_kontrol_formu" USING "btree" ("makine_id");



CREATE INDEX "idx_makine_kullanim_baslangic" ON "public"."makine_kullanim" USING "btree" ("baslangic_zamani");



CREATE INDEX "idx_makine_kullanim_kullanici_id" ON "public"."makine_kullanim" USING "btree" ("kullanici_id");



CREATE INDEX "idx_makine_turu" ON "public"."makine" USING "btree" ("makine_tur_id");



CREATE INDEX "idx_mkullanim_makine" ON "public"."makine_kullanim" USING "btree" ("makine_id");



CREATE INDEX "idx_operator_id" ON "public"."gunluk_kontrol_formu" USING "btree" ("kullanici_id");



CREATE INDEX "idx_risk_makine" ON "public"."risk_skoru" USING "btree" ("makine_id");



CREATE INDEX "idx_risk_tarih" ON "public"."risk_skoru" USING "btree" ("hesaplama_tarihi");



CREATE INDEX "idx_sablon_id" ON "public"."gunluk_kontrol_formu" USING "btree" ("sablon_id");



CREATE INDEX "idx_sablon_m_turu" ON "public"."kontrol_sablonu" USING "btree" ("makine_tur_id");



CREATE INDEX "idx_spuan_firma" ON "public"."servis_puan" USING "btree" ("servis_firma_id");



CREATE INDEX "idx_spuan_kullanici" ON "public"."servis_puan" USING "btree" ("puanlayan_kullanici_id");



CREATE INDEX "idx_tarih" ON "public"."gunluk_kontrol_formu" USING "btree" ("kontrol_tarihi");



CREATE INDEX "idx_tespit_form" ON "public"."ai_ariza_tespit" USING "btree" ("form_id");



CREATE INDEX "idx_tespit_madde" ON "public"."ai_ariza_tespit" USING "btree" ("madde_id");



CREATE INDEX "idx_tespit_makine" ON "public"."ai_ariza_tespit" USING "btree" ("makine_id");



CREATE INDEX "idx_tetik_form" ON "public"."arizayi_tetikleyen_form" USING "btree" ("form_id");



CREATE INDEX "idx_tetik_madde" ON "public"."arizayi_tetikleyen_form" USING "btree" ("madde_id");



CREATE INDEX "idx_tetik_tarih" ON "public"."arizayi_tetikleyen_form" USING "btree" ("tespit_tarihi");



CREATE INDEX "idx_tpuan_tedarikci" ON "public"."tedarikci_puan" USING "btree" ("tedarikci_id");



CREATE INDEX "idx_uretim_makine" ON "public"."uretim_kaydi" USING "btree" ("makine_id");



CREATE INDEX "idx_uretim_makine_tarih" ON "public"."uretim_kaydi" USING "btree" ("makine_id", "vardiya_tarihi");



CREATE INDEX "idx_uretim_tarih" ON "public"."uretim_kaydi" USING "btree" ("vardiya_tarihi");



CREATE UNIQUE INDEX "makine_ozellikleri_makine_id_key" ON "public"."makine_ozellikleri" USING "btree" ("makine_id");



CREATE UNIQUE INDEX "parca_adi" ON "public"."parca" USING "btree" ("parca_adi");



CREATE UNIQUE INDEX "unique_kategori_adi" ON "public"."parca_kategori" USING "btree" ("kategori_adi");



CREATE UNIQUE INDEX "unique_kullanici" ON "public"."kullanici" USING "btree" ("kullanici_adi");



CREATE UNIQUE INDEX "unique_telefon" ON "public"."iletisim" USING "btree" ("telefon");



CREATE UNIQUE INDEX "uq_makine_qr" ON "public"."makine" USING "btree" ("makine_qr");



CREATE UNIQUE INDEX "uq_seri_no" ON "public"."makine" USING "btree" ("seri_no");



CREATE UNIQUE INDEX "uq_vergi_no" ON "public"."firma" USING "btree" ("vergi_no");



CREATE OR REPLACE TRIGGER "trg_bakim_ariza_kapat" AFTER INSERT ON "public"."bakim_kaydi" FOR EACH ROW WHEN (("new"."ariza_id" IS NOT NULL)) EXECUTE FUNCTION "public"."fn_bakim_girince_arizayi_kapat"();



CREATE OR REPLACE TRIGGER "trg_stok_degisim_takip" AFTER INSERT OR UPDATE ON "public"."parca" FOR EACH ROW EXECUTE FUNCTION "public"."fnk_stok_hareket_kaydet"();



ALTER TABLE ONLY "public"."servis_puan"
    ADD CONSTRAINT "firma_fk" FOREIGN KEY ("servis_firma_id") REFERENCES "public"."servis_firma"("servis_firma_id");



ALTER TABLE ONLY "public"."firma"
    ADD CONSTRAINT "fk_abonelik" FOREIGN KEY ("abonelik_tip_id") REFERENCES "public"."abonelik_tipi"("abonelik_tip_id");



ALTER TABLE ONLY "public"."ai_model_log"
    ADD CONSTRAINT "fk_ai_log" FOREIGN KEY ("makine_id") REFERENCES "public"."makine"("makine_id");



ALTER TABLE ONLY "public"."arizayi_tetikleyen_form"
    ADD CONSTRAINT "fk_ariza" FOREIGN KEY ("ariza_id") REFERENCES "public"."ariza_kaydi"("ariza_id");



ALTER TABLE ONLY "public"."bakim_kaydi"
    ADD CONSTRAINT "fk_ariza" FOREIGN KEY ("ariza_id") REFERENCES "public"."ariza_kaydi"("ariza_id");



ALTER TABLE ONLY "public"."ariza_kaydi"
    ADD CONSTRAINT "fk_ariza_tur" FOREIGN KEY ("ariza_tur_id") REFERENCES "public"."ariza_turu"("ariza_tur_id");



ALTER TABLE ONLY "public"."bakim_kaydi"
    ADD CONSTRAINT "fk_bakim" FOREIGN KEY ("bakim_tur_id") REFERENCES "public"."bakim_turu"("bakim_tur_id");



ALTER TABLE ONLY "public"."parca_degisim"
    ADD CONSTRAINT "fk_bakim" FOREIGN KEY ("bakim_id") REFERENCES "public"."bakim_kaydi"("bakim_id");



ALTER TABLE ONLY "public"."durus_kaydi"
    ADD CONSTRAINT "fk_durus_kullanici" FOREIGN KEY ("kullanici_id") REFERENCES "public"."kullanici"("kullanici_id");



ALTER TABLE ONLY "public"."durus_kaydi"
    ADD CONSTRAINT "fk_durus_makine" FOREIGN KEY ("makine_id") REFERENCES "public"."makine"("makine_id");



ALTER TABLE ONLY "public"."kullanici"
    ADD CONSTRAINT "fk_firma" FOREIGN KEY ("firma_id") REFERENCES "public"."firma"("firma_id");



ALTER TABLE ONLY "public"."makine"
    ADD CONSTRAINT "fk_firma" FOREIGN KEY ("firma_id") REFERENCES "public"."firma"("firma_id");



ALTER TABLE ONLY "public"."ai_ariza_tespit"
    ADD CONSTRAINT "fk_form" FOREIGN KEY ("form_id") REFERENCES "public"."gunluk_kontrol_formu"("form_id");



ALTER TABLE ONLY "public"."ai_model_log"
    ADD CONSTRAINT "fk_form" FOREIGN KEY ("form_id") REFERENCES "public"."gunluk_kontrol_formu"("form_id");



ALTER TABLE ONLY "public"."arizayi_tetikleyen_form"
    ADD CONSTRAINT "fk_form" FOREIGN KEY ("form_id") REFERENCES "public"."gunluk_kontrol_formu"("form_id");



ALTER TABLE ONLY "public"."form_madde_cevap"
    ADD CONSTRAINT "fk_form" FOREIGN KEY ("form_id") REFERENCES "public"."gunluk_kontrol_formu"("form_id");



ALTER TABLE ONLY "public"."makine"
    ADD CONSTRAINT "fk_garanti_id" FOREIGN KEY ("garanti_firma_id") REFERENCES "public"."garanti_firma"("garanti_firma_id");



ALTER TABLE ONLY "public"."firma"
    ADD CONSTRAINT "fk_iletisim" FOREIGN KEY ("iletisim_id") REFERENCES "public"."iletisim"("iletisim_id");



ALTER TABLE ONLY "public"."garanti_firma"
    ADD CONSTRAINT "fk_iletisim" FOREIGN KEY ("iletisim_id") REFERENCES "public"."iletisim"("iletisim_id");



ALTER TABLE ONLY "public"."servis_firma"
    ADD CONSTRAINT "fk_iletisim" FOREIGN KEY ("iletisim_id") REFERENCES "public"."iletisim"("iletisim_id");



ALTER TABLE ONLY "public"."tedarikci"
    ADD CONSTRAINT "fk_iletisim" FOREIGN KEY ("iletisim_id") REFERENCES "public"."iletisim"("iletisim_id");



ALTER TABLE ONLY "public"."parca"
    ADD CONSTRAINT "fk_kategori" FOREIGN KEY ("kategori_id") REFERENCES "public"."parca_kategori"("kategori_id");



ALTER TABLE ONLY "public"."ai_model_log"
    ADD CONSTRAINT "fk_kullanici" FOREIGN KEY ("kullanici_id") REFERENCES "public"."kullanici"("kullanici_id");



ALTER TABLE ONLY "public"."bakim_kaydi"
    ADD CONSTRAINT "fk_kullanici" FOREIGN KEY ("kullanici_id") REFERENCES "public"."kullanici"("kullanici_id") NOT VALID;



ALTER TABLE ONLY "public"."gunluk_kontrol_formu"
    ADD CONSTRAINT "fk_kullanici" FOREIGN KEY ("kullanici_id") REFERENCES "public"."kullanici"("kullanici_id");



ALTER TABLE ONLY "public"."makine_kullanim"
    ADD CONSTRAINT "fk_kullanici" FOREIGN KEY ("kullanici_id") REFERENCES "public"."kullanici"("kullanici_id");



ALTER TABLE ONLY "public"."tedarikci_puan"
    ADD CONSTRAINT "fk_kullanici" FOREIGN KEY ("puanlayan_kullanici_id") REFERENCES "public"."kullanici"("kullanici_id");



ALTER TABLE ONLY "public"."ai_ariza_tespit"
    ADD CONSTRAINT "fk_madde" FOREIGN KEY ("madde_id") REFERENCES "public"."kontrol_maddesi"("madde_id");



ALTER TABLE ONLY "public"."arizayi_tetikleyen_form"
    ADD CONSTRAINT "fk_madde" FOREIGN KEY ("madde_id") REFERENCES "public"."kontrol_maddesi"("madde_id");



ALTER TABLE ONLY "public"."form_madde_cevap"
    ADD CONSTRAINT "fk_madde" FOREIGN KEY ("soru_referans_id") REFERENCES "public"."kontrol_maddesi"("madde_id");



ALTER TABLE ONLY "public"."ai_ariza_tespit"
    ADD CONSTRAINT "fk_makine" FOREIGN KEY ("makine_id") REFERENCES "public"."makine"("makine_id");



ALTER TABLE ONLY "public"."ariza_kaydi"
    ADD CONSTRAINT "fk_makine" FOREIGN KEY ("makine_id") REFERENCES "public"."makine"("makine_id");



ALTER TABLE ONLY "public"."bakim_kaydi"
    ADD CONSTRAINT "fk_makine" FOREIGN KEY ("makine_id") REFERENCES "public"."makine"("makine_id");



ALTER TABLE ONLY "public"."gunluk_kontrol_formu"
    ADD CONSTRAINT "fk_makine" FOREIGN KEY ("makine_id") REFERENCES "public"."makine"("makine_id");



ALTER TABLE ONLY "public"."lokasyon"
    ADD CONSTRAINT "fk_makine" FOREIGN KEY ("makine_id") REFERENCES "public"."makine"("makine_id");



ALTER TABLE ONLY "public"."makine_kullanim"
    ADD CONSTRAINT "fk_makine" FOREIGN KEY ("makine_id") REFERENCES "public"."makine"("makine_id");



ALTER TABLE ONLY "public"."makine_ozellikleri"
    ADD CONSTRAINT "fk_makine" FOREIGN KEY ("makine_id") REFERENCES "public"."makine"("makine_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."risk_skoru"
    ADD CONSTRAINT "fk_makine" FOREIGN KEY ("makine_id") REFERENCES "public"."makine"("makine_id");



ALTER TABLE ONLY "public"."makine"
    ADD CONSTRAINT "fk_makine_turu" FOREIGN KEY ("makine_tur_id") REFERENCES "public"."makine_turu"("makine_tur_id");



ALTER TABLE ONLY "public"."parca_degisim"
    ADD CONSTRAINT "fk_parca" FOREIGN KEY ("parca_id") REFERENCES "public"."parca"("parca_id");



ALTER TABLE ONLY "public"."tedarikci_parca"
    ADD CONSTRAINT "fk_parca" FOREIGN KEY ("parca_id") REFERENCES "public"."parca"("parca_id");



ALTER TABLE ONLY "public"."kullanici"
    ADD CONSTRAINT "fk_rol" FOREIGN KEY ("rol_id") REFERENCES "public"."rol"("rol_id");



ALTER TABLE ONLY "public"."gunluk_kontrol_formu"
    ADD CONSTRAINT "fk_sablon" FOREIGN KEY ("sablon_id") REFERENCES "public"."kontrol_sablonu"("sablon_id");



ALTER TABLE ONLY "public"."kontrol_sablonu"
    ADD CONSTRAINT "fk_sablon_kontrol" FOREIGN KEY ("makine_tur_id") REFERENCES "public"."makine_turu"("makine_tur_id");



ALTER TABLE ONLY "public"."firma"
    ADD CONSTRAINT "fk_sektor" FOREIGN KEY ("sektor_id") REFERENCES "public"."sektor"("sektor_id");



ALTER TABLE ONLY "public"."bakim_kaydi"
    ADD CONSTRAINT "fk_servis" FOREIGN KEY ("servis_firma_id") REFERENCES "public"."servis_firma"("servis_firma_id");



ALTER TABLE ONLY "public"."bakim_kaydi"
    ADD CONSTRAINT "fk_servis_puan_baglantisi" FOREIGN KEY ("servis_puan_id") REFERENCES "public"."servis_puan"("puan_id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."bakim_kaydi"
    ADD CONSTRAINT "fk_servis_sorumlu" FOREIGN KEY ("sorumlu_id") REFERENCES "public"."servis_sorumlusu"("sorumlu_id");



ALTER TABLE ONLY "public"."servis_sorumlusu"
    ADD CONSTRAINT "fk_sorumlusu" FOREIGN KEY ("servis_firma_id") REFERENCES "public"."servis_firma"("servis_firma_id");



ALTER TABLE ONLY "public"."parca"
    ADD CONSTRAINT "fk_tedarikci" FOREIGN KEY ("tedarikci_id") REFERENCES "public"."tedarikci"("tedarikci_id");



ALTER TABLE ONLY "public"."tedarikci_parca"
    ADD CONSTRAINT "fk_tedarikci" FOREIGN KEY ("tedarik_id") REFERENCES "public"."tedarikci"("tedarikci_id");



ALTER TABLE ONLY "public"."uretim_kaydi"
    ADD CONSTRAINT "fk_uretim_kullanici" FOREIGN KEY ("kullanici_id") REFERENCES "public"."kullanici"("kullanici_id");



ALTER TABLE ONLY "public"."uretim_kaydi"
    ADD CONSTRAINT "fk_uretim_makine" FOREIGN KEY ("makine_id") REFERENCES "public"."makine"("makine_id");



ALTER TABLE ONLY "public"."servis_puan"
    ADD CONSTRAINT "kullanici_fk" FOREIGN KEY ("puanlayan_kullanici_id") REFERENCES "public"."kullanici"("kullanici_id");



ALTER TABLE ONLY "public"."lokasyon"
    ADD CONSTRAINT "lokasyon_firma_id_fkey" FOREIGN KEY ("firma_id") REFERENCES "public"."firma"("firma_id");



ALTER TABLE ONLY "public"."oee_raporlari"
    ADD CONSTRAINT "oee_raporlari_makine_id_fkey" FOREIGN KEY ("makine_id") REFERENCES "public"."makine"("makine_id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."servis_firma_uzmanlik"
    ADD CONSTRAINT "servis_firma_uzmanlik_servis_firma_id_fkey" FOREIGN KEY ("servis_firma_id") REFERENCES "public"."servis_firma"("servis_firma_id");



ALTER TABLE ONLY "public"."tedarikci_puan"
    ADD CONSTRAINT "tk_tedarikci" FOREIGN KEY ("tedarikci_id") REFERENCES "public"."tedarikci"("tedarikci_id");



CREATE POLICY "Enable all for development" ON "public"."abonelik_tipi" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."ai_ariza_tespit" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."ai_model_log" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."ariza_kaydi" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."ariza_turu" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."arizayi_tetikleyen_form" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."bakim_kaydi" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."bakim_turu" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."durus_kaydi" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."firma" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."form_madde_cevap" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."garanti_firma" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."genel_sorular" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."gunluk_kontrol_formu" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."iletisim" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."kontrol_maddesi" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."kontrol_sablonu" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."kullanici" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."lokasyon" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."makine" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."makine_kullanim" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."makine_ozellikleri" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."makine_turu" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."oee_raporlari" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."parca" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."parca_degisim" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."parca_kategori" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."parca_stok_hareketleri" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."risk_skoru" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."rol" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."sektor" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."servis_firma" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."servis_firma_uzmanlik" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."servis_puan" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."servis_sorumlusu" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."tedarikci" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."tedarikci_parca" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."tedarikci_puan" USING (true) WITH CHECK (true);



CREATE POLICY "Enable all for development" ON "public"."uretim_kaydi" USING (true) WITH CHECK (true);



CREATE POLICY "Enable read access for all users" ON "public"."makine" FOR SELECT USING (true);



ALTER TABLE "public"."ai_ariza_tespit" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."ai_model_log" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."arizayi_tetikleyen_form" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."bakim_kaydi" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."bakim_turu" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."durus_kaydi" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."firma" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."form_madde_cevap" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."garanti_firma" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."genel_sorular" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."gunluk_kontrol_formu" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."iletisim" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."kontrol_maddesi" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."kontrol_sablonu" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."kullanici" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."lokasyon" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."makine_kullanim" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."makine_ozellikleri" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."makine_turu" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."oee_raporlari" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."parca" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."parca_degisim" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."parca_kategori" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."parca_stok_hareketleri" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."risk_skoru" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."rol" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."sektor" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."servis_firma" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."servis_firma_uzmanlik" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."servis_puan" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."servis_sorumlusu" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."tedarikci" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."tedarikci_parca" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."tedarikci_puan" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."uretim_kaydi" ENABLE ROW LEVEL SECURITY;




ALTER PUBLICATION "supabase_realtime" OWNER TO "postgres";


GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";






















































































































































GRANT ALL ON FUNCTION "public"."fn_bakim_girince_arizayi_kapat"() TO "anon";
GRANT ALL ON FUNCTION "public"."fn_bakim_girince_arizayi_kapat"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."fn_bakim_girince_arizayi_kapat"() TO "service_role";



GRANT ALL ON FUNCTION "public"."fnk_stok_hareket_kaydet"() TO "anon";
GRANT ALL ON FUNCTION "public"."fnk_stok_hareket_kaydet"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."fnk_stok_hareket_kaydet"() TO "service_role";



GRANT ALL ON FUNCTION "public"."func_form_sonrasi_tetikle"() TO "anon";
GRANT ALL ON FUNCTION "public"."func_form_sonrasi_tetikle"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."func_form_sonrasi_tetikle"() TO "service_role";



GRANT ALL ON FUNCTION "public"."get_sorular"("p_makine_id" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."get_sorular"("p_makine_id" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."get_sorular"("p_makine_id" integer) TO "service_role";



GRANT ALL ON PROCEDURE "public"."pr_ariza_kayit"(IN "p_makine_adi" character varying, IN "p_ariza_tur_adi" character varying, IN "p_tespit_kaynagi" character varying, IN "p_aciklama" "text", IN "p_baslangic_zamani" "date") TO "anon";
GRANT ALL ON PROCEDURE "public"."pr_ariza_kayit"(IN "p_makine_adi" character varying, IN "p_ariza_tur_adi" character varying, IN "p_tespit_kaynagi" character varying, IN "p_aciklama" "text", IN "p_baslangic_zamani" "date") TO "authenticated";
GRANT ALL ON PROCEDURE "public"."pr_ariza_kayit"(IN "p_makine_adi" character varying, IN "p_ariza_tur_adi" character varying, IN "p_tespit_kaynagi" character varying, IN "p_aciklama" "text", IN "p_baslangic_zamani" "date") TO "service_role";



GRANT ALL ON PROCEDURE "public"."pr_kontrol_kaydet"(IN "p_makine_id" integer, IN "p_kullanici_id" integer, IN "p_sablon_id" integer, IN "p_genel_not" "text", IN "p_cevaplar" "jsonb") TO "anon";
GRANT ALL ON PROCEDURE "public"."pr_kontrol_kaydet"(IN "p_makine_id" integer, IN "p_kullanici_id" integer, IN "p_sablon_id" integer, IN "p_genel_not" "text", IN "p_cevaplar" "jsonb") TO "authenticated";
GRANT ALL ON PROCEDURE "public"."pr_kontrol_kaydet"(IN "p_makine_id" integer, IN "p_kullanici_id" integer, IN "p_sablon_id" integer, IN "p_genel_not" "text", IN "p_cevaplar" "jsonb") TO "service_role";



GRANT ALL ON PROCEDURE "public"."pr_makine_operator"(IN "p_operator_id" integer, IN "p_makine_id" integer) TO "anon";
GRANT ALL ON PROCEDURE "public"."pr_makine_operator"(IN "p_operator_id" integer, IN "p_makine_id" integer) TO "authenticated";
GRANT ALL ON PROCEDURE "public"."pr_makine_operator"(IN "p_operator_id" integer, IN "p_makine_id" integer) TO "service_role";



GRANT ALL ON PROCEDURE "public"."sp_bakim_ekle"(IN "p_makine_adi" character varying, IN "p_bakim_yapan_telefon" character varying, IN "p_servis_firma_adi" character varying, IN "p_bakim_maliyet" numeric, IN "p_aciklama" "text", IN "p_bakim_turu_adi" character varying, IN "p_durus_suresi" numeric, IN "p_firma_telefon" character varying, IN "p_parca_verisi" "jsonb") TO "anon";
GRANT ALL ON PROCEDURE "public"."sp_bakim_ekle"(IN "p_makine_adi" character varying, IN "p_bakim_yapan_telefon" character varying, IN "p_servis_firma_adi" character varying, IN "p_bakim_maliyet" numeric, IN "p_aciklama" "text", IN "p_bakim_turu_adi" character varying, IN "p_durus_suresi" numeric, IN "p_firma_telefon" character varying, IN "p_parca_verisi" "jsonb") TO "authenticated";
GRANT ALL ON PROCEDURE "public"."sp_bakim_ekle"(IN "p_makine_adi" character varying, IN "p_bakim_yapan_telefon" character varying, IN "p_servis_firma_adi" character varying, IN "p_bakim_maliyet" numeric, IN "p_aciklama" "text", IN "p_bakim_turu_adi" character varying, IN "p_durus_suresi" numeric, IN "p_firma_telefon" character varying, IN "p_parca_verisi" "jsonb") TO "service_role";



GRANT ALL ON PROCEDURE "public"."sp_garanti_firmasi_kaydet"(IN "p_garanti_firma_adi" character varying, IN "p_telefon" character varying, IN "p_email" character varying, IN "p_il" character varying, IN "p_ilce" character varying, IN "p_acik_adres" character varying, INOUT "p_out_garanti_firma_id" integer) TO "anon";
GRANT ALL ON PROCEDURE "public"."sp_garanti_firmasi_kaydet"(IN "p_garanti_firma_adi" character varying, IN "p_telefon" character varying, IN "p_email" character varying, IN "p_il" character varying, IN "p_ilce" character varying, IN "p_acik_adres" character varying, INOUT "p_out_garanti_firma_id" integer) TO "authenticated";
GRANT ALL ON PROCEDURE "public"."sp_garanti_firmasi_kaydet"(IN "p_garanti_firma_adi" character varying, IN "p_telefon" character varying, IN "p_email" character varying, IN "p_il" character varying, IN "p_ilce" character varying, IN "p_acik_adres" character varying, INOUT "p_out_garanti_firma_id" integer) TO "service_role";



GRANT ALL ON PROCEDURE "public"."sp_makine_temel_kaydet"(IN "p_firma_adi" character varying, IN "p_makine_tur_adi" character varying, IN "p_makine_ad" character varying, IN "p_makine_qr" character varying, IN "p_seri_no" character varying, IN "p_satin_alma_tarihi" "date", IN "p_satin_alma_maliyeti" numeric, IN "p_garanti_suresi" integer, IN "p_toplam_calisma_saati" integer, IN "p_risk_katsayisi" numeric, IN "p_servis_pin" integer, IN "p_teknik_ozellikler" "jsonb", IN "p_telefon" character varying, IN "p_email" character varying, IN "p_il" character varying, IN "p_ilce" character varying, IN "p_acik_adres" character varying) TO "anon";
GRANT ALL ON PROCEDURE "public"."sp_makine_temel_kaydet"(IN "p_firma_adi" character varying, IN "p_makine_tur_adi" character varying, IN "p_makine_ad" character varying, IN "p_makine_qr" character varying, IN "p_seri_no" character varying, IN "p_satin_alma_tarihi" "date", IN "p_satin_alma_maliyeti" numeric, IN "p_garanti_suresi" integer, IN "p_toplam_calisma_saati" integer, IN "p_risk_katsayisi" numeric, IN "p_servis_pin" integer, IN "p_teknik_ozellikler" "jsonb", IN "p_telefon" character varying, IN "p_email" character varying, IN "p_il" character varying, IN "p_ilce" character varying, IN "p_acik_adres" character varying) TO "authenticated";
GRANT ALL ON PROCEDURE "public"."sp_makine_temel_kaydet"(IN "p_firma_adi" character varying, IN "p_makine_tur_adi" character varying, IN "p_makine_ad" character varying, IN "p_makine_qr" character varying, IN "p_seri_no" character varying, IN "p_satin_alma_tarihi" "date", IN "p_satin_alma_maliyeti" numeric, IN "p_garanti_suresi" integer, IN "p_toplam_calisma_saati" integer, IN "p_risk_katsayisi" numeric, IN "p_servis_pin" integer, IN "p_teknik_ozellikler" "jsonb", IN "p_telefon" character varying, IN "p_email" character varying, IN "p_il" character varying, IN "p_ilce" character varying, IN "p_acik_adres" character varying) TO "service_role";



GRANT ALL ON PROCEDURE "public"."sp_parca_ekle"(IN "p_parca_adi" "text", IN "p_tahmini_omur_saati" numeric, IN "p_parca_maliyeti" integer, IN "p_stok_miktari" integer, IN "p_min_stok_seviyesi" integer, IN "p_tedarik_gun_suresi" integer, IN "p_kategori_adi" character varying, IN "p_tedarikci_firma_adi" character varying) TO "anon";
GRANT ALL ON PROCEDURE "public"."sp_parca_ekle"(IN "p_parca_adi" "text", IN "p_tahmini_omur_saati" numeric, IN "p_parca_maliyeti" integer, IN "p_stok_miktari" integer, IN "p_min_stok_seviyesi" integer, IN "p_tedarik_gun_suresi" integer, IN "p_kategori_adi" character varying, IN "p_tedarikci_firma_adi" character varying) TO "authenticated";
GRANT ALL ON PROCEDURE "public"."sp_parca_ekle"(IN "p_parca_adi" "text", IN "p_tahmini_omur_saati" numeric, IN "p_parca_maliyeti" integer, IN "p_stok_miktari" integer, IN "p_min_stok_seviyesi" integer, IN "p_tedarik_gun_suresi" integer, IN "p_kategori_adi" character varying, IN "p_tedarikci_firma_adi" character varying) TO "service_role";



GRANT ALL ON PROCEDURE "public"."sp_tedarikci_ekle"(IN "p_firma_adi" character varying, IN "p_telefon" character varying, IN "p_mail" character varying, IN "p_il" character varying, IN "p_ilce" character varying, IN "p_acik_adres" "text", IN "p_vergi_no" character varying, IN "p_yetkili_kisi" character varying) TO "anon";
GRANT ALL ON PROCEDURE "public"."sp_tedarikci_ekle"(IN "p_firma_adi" character varying, IN "p_telefon" character varying, IN "p_mail" character varying, IN "p_il" character varying, IN "p_ilce" character varying, IN "p_acik_adres" "text", IN "p_vergi_no" character varying, IN "p_yetkili_kisi" character varying) TO "authenticated";
GRANT ALL ON PROCEDURE "public"."sp_tedarikci_ekle"(IN "p_firma_adi" character varying, IN "p_telefon" character varying, IN "p_mail" character varying, IN "p_il" character varying, IN "p_ilce" character varying, IN "p_acik_adres" "text", IN "p_vergi_no" character varying, IN "p_yetkili_kisi" character varying) TO "service_role";


















GRANT ALL ON SEQUENCE "public"."abonelik_tipi_abonelik_tip_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."abonelik_tipi_abonelik_tip_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."abonelik_tipi_abonelik_tip_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."abonelik_tipi" TO "anon";
GRANT ALL ON TABLE "public"."abonelik_tipi" TO "authenticated";
GRANT ALL ON TABLE "public"."abonelik_tipi" TO "service_role";



GRANT ALL ON SEQUENCE "public"."ai_ariza_tespit_tespit_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."ai_ariza_tespit_tespit_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."ai_ariza_tespit_tespit_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."ai_ariza_tespit" TO "anon";
GRANT ALL ON TABLE "public"."ai_ariza_tespit" TO "authenticated";
GRANT ALL ON TABLE "public"."ai_ariza_tespit" TO "service_role";



GRANT ALL ON SEQUENCE "public"."ai_model_log_log_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."ai_model_log_log_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."ai_model_log_log_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."ai_model_log" TO "anon";
GRANT ALL ON TABLE "public"."ai_model_log" TO "authenticated";
GRANT ALL ON TABLE "public"."ai_model_log" TO "service_role";



GRANT ALL ON SEQUENCE "public"."ariza_kaydi_ariza_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."ariza_kaydi_ariza_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."ariza_kaydi_ariza_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."ariza_kaydi" TO "anon";
GRANT ALL ON TABLE "public"."ariza_kaydi" TO "authenticated";
GRANT ALL ON TABLE "public"."ariza_kaydi" TO "service_role";



GRANT ALL ON SEQUENCE "public"."ariza_turu_ariza_tur_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."ariza_turu_ariza_tur_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."ariza_turu_ariza_tur_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."ariza_turu" TO "anon";
GRANT ALL ON TABLE "public"."ariza_turu" TO "authenticated";
GRANT ALL ON TABLE "public"."ariza_turu" TO "service_role";



GRANT ALL ON SEQUENCE "public"."arizayi_tetikleyen_form_tetik_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."arizayi_tetikleyen_form_tetik_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."arizayi_tetikleyen_form_tetik_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."arizayi_tetikleyen_form" TO "anon";
GRANT ALL ON TABLE "public"."arizayi_tetikleyen_form" TO "authenticated";
GRANT ALL ON TABLE "public"."arizayi_tetikleyen_form" TO "service_role";



GRANT ALL ON SEQUENCE "public"."bakim_kaydi_bakim_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."bakim_kaydi_bakim_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."bakim_kaydi_bakim_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."bakim_kaydi" TO "anon";
GRANT ALL ON TABLE "public"."bakim_kaydi" TO "authenticated";
GRANT ALL ON TABLE "public"."bakim_kaydi" TO "service_role";



GRANT ALL ON SEQUENCE "public"."bakim_turu_bakim_tur_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."bakim_turu_bakim_tur_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."bakim_turu_bakim_tur_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."bakim_turu" TO "anon";
GRANT ALL ON TABLE "public"."bakim_turu" TO "authenticated";
GRANT ALL ON TABLE "public"."bakim_turu" TO "service_role";



GRANT ALL ON SEQUENCE "public"."durus_kaydi_durus_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."durus_kaydi_durus_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."durus_kaydi_durus_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."durus_kaydi" TO "anon";
GRANT ALL ON TABLE "public"."durus_kaydi" TO "authenticated";
GRANT ALL ON TABLE "public"."durus_kaydi" TO "service_role";



GRANT ALL ON SEQUENCE "public"."firma_firma_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."firma_firma_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."firma_firma_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."firma" TO "anon";
GRANT ALL ON TABLE "public"."firma" TO "authenticated";
GRANT ALL ON TABLE "public"."firma" TO "service_role";



GRANT ALL ON SEQUENCE "public"."form_madde_cevap_cevap_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."form_madde_cevap_cevap_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."form_madde_cevap_cevap_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."form_madde_cevap" TO "anon";
GRANT ALL ON TABLE "public"."form_madde_cevap" TO "authenticated";
GRANT ALL ON TABLE "public"."form_madde_cevap" TO "service_role";



GRANT ALL ON SEQUENCE "public"."garanti_firma_garanti_firma_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."garanti_firma_garanti_firma_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."garanti_firma_garanti_firma_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."garanti_firma" TO "anon";
GRANT ALL ON TABLE "public"."garanti_firma" TO "authenticated";
GRANT ALL ON TABLE "public"."garanti_firma" TO "service_role";



GRANT ALL ON SEQUENCE "public"."genel_sorular_genel_soru_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."genel_sorular_genel_soru_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."genel_sorular_genel_soru_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."genel_sorular" TO "anon";
GRANT ALL ON TABLE "public"."genel_sorular" TO "authenticated";
GRANT ALL ON TABLE "public"."genel_sorular" TO "service_role";



GRANT ALL ON SEQUENCE "public"."gunluk_kontrol_formu_form_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."gunluk_kontrol_formu_form_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."gunluk_kontrol_formu_form_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."gunluk_kontrol_formu" TO "anon";
GRANT ALL ON TABLE "public"."gunluk_kontrol_formu" TO "authenticated";
GRANT ALL ON TABLE "public"."gunluk_kontrol_formu" TO "service_role";



GRANT ALL ON SEQUENCE "public"."iletisim_iletisim_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."iletisim_iletisim_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."iletisim_iletisim_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."iletisim" TO "anon";
GRANT ALL ON TABLE "public"."iletisim" TO "authenticated";
GRANT ALL ON TABLE "public"."iletisim" TO "service_role";



GRANT ALL ON SEQUENCE "public"."kontrol_maddesi_madde_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."kontrol_maddesi_madde_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."kontrol_maddesi_madde_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."kontrol_maddesi" TO "anon";
GRANT ALL ON TABLE "public"."kontrol_maddesi" TO "authenticated";
GRANT ALL ON TABLE "public"."kontrol_maddesi" TO "service_role";



GRANT ALL ON SEQUENCE "public"."kontrol_sablonu_sablon_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."kontrol_sablonu_sablon_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."kontrol_sablonu_sablon_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."kontrol_sablonu" TO "anon";
GRANT ALL ON TABLE "public"."kontrol_sablonu" TO "authenticated";
GRANT ALL ON TABLE "public"."kontrol_sablonu" TO "service_role";



GRANT ALL ON SEQUENCE "public"."kullanici_kullanici_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."kullanici_kullanici_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."kullanici_kullanici_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."kullanici" TO "anon";
GRANT ALL ON TABLE "public"."kullanici" TO "authenticated";
GRANT ALL ON TABLE "public"."kullanici" TO "service_role";



GRANT ALL ON SEQUENCE "public"."lokasyon_lokasyon_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."lokasyon_lokasyon_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."lokasyon_lokasyon_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."lokasyon" TO "anon";
GRANT ALL ON TABLE "public"."lokasyon" TO "authenticated";
GRANT ALL ON TABLE "public"."lokasyon" TO "service_role";



GRANT ALL ON SEQUENCE "public"."makine_makine_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."makine_makine_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."makine_makine_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."makine" TO "anon";
GRANT ALL ON TABLE "public"."makine" TO "authenticated";
GRANT ALL ON TABLE "public"."makine" TO "service_role";



GRANT ALL ON SEQUENCE "public"."makine_kullanim_kullanim_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."makine_kullanim_kullanim_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."makine_kullanim_kullanim_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."makine_kullanim" TO "anon";
GRANT ALL ON TABLE "public"."makine_kullanim" TO "authenticated";
GRANT ALL ON TABLE "public"."makine_kullanim" TO "service_role";



GRANT ALL ON SEQUENCE "public"."makine_ozellikleri_ozellik_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."makine_ozellikleri_ozellik_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."makine_ozellikleri_ozellik_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."makine_ozellikleri" TO "anon";
GRANT ALL ON TABLE "public"."makine_ozellikleri" TO "authenticated";
GRANT ALL ON TABLE "public"."makine_ozellikleri" TO "service_role";



GRANT ALL ON SEQUENCE "public"."makine_turu_makine_tur_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."makine_turu_makine_tur_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."makine_turu_makine_tur_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."makine_turu" TO "anon";
GRANT ALL ON TABLE "public"."makine_turu" TO "authenticated";
GRANT ALL ON TABLE "public"."makine_turu" TO "service_role";



GRANT ALL ON SEQUENCE "public"."oee_raporlari_rapor_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."oee_raporlari_rapor_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."oee_raporlari_rapor_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."oee_raporlari" TO "anon";
GRANT ALL ON TABLE "public"."oee_raporlari" TO "authenticated";
GRANT ALL ON TABLE "public"."oee_raporlari" TO "service_role";



GRANT ALL ON SEQUENCE "public"."parca_parca_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."parca_parca_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."parca_parca_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."parca" TO "anon";
GRANT ALL ON TABLE "public"."parca" TO "authenticated";
GRANT ALL ON TABLE "public"."parca" TO "service_role";



GRANT ALL ON SEQUENCE "public"."parca_degisim_parca_degisim_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."parca_degisim_parca_degisim_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."parca_degisim_parca_degisim_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."parca_degisim" TO "anon";
GRANT ALL ON TABLE "public"."parca_degisim" TO "authenticated";
GRANT ALL ON TABLE "public"."parca_degisim" TO "service_role";



GRANT ALL ON SEQUENCE "public"."parca_kategori_kategori_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."parca_kategori_kategori_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."parca_kategori_kategori_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."parca_kategori" TO "anon";
GRANT ALL ON TABLE "public"."parca_kategori" TO "authenticated";
GRANT ALL ON TABLE "public"."parca_kategori" TO "service_role";



GRANT ALL ON SEQUENCE "public"."parca_stok_hareketleri_hareket_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."parca_stok_hareketleri_hareket_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."parca_stok_hareketleri_hareket_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."parca_stok_hareketleri" TO "anon";
GRANT ALL ON TABLE "public"."parca_stok_hareketleri" TO "authenticated";
GRANT ALL ON TABLE "public"."parca_stok_hareketleri" TO "service_role";



GRANT ALL ON SEQUENCE "public"."risk_skoru_risk_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."risk_skoru_risk_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."risk_skoru_risk_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."risk_skoru" TO "anon";
GRANT ALL ON TABLE "public"."risk_skoru" TO "authenticated";
GRANT ALL ON TABLE "public"."risk_skoru" TO "service_role";



GRANT ALL ON SEQUENCE "public"."rol_rol_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."rol_rol_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."rol_rol_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."rol" TO "anon";
GRANT ALL ON TABLE "public"."rol" TO "authenticated";
GRANT ALL ON TABLE "public"."rol" TO "service_role";



GRANT ALL ON SEQUENCE "public"."sektor_sektor_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."sektor_sektor_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."sektor_sektor_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."sektor" TO "anon";
GRANT ALL ON TABLE "public"."sektor" TO "authenticated";
GRANT ALL ON TABLE "public"."sektor" TO "service_role";



GRANT ALL ON SEQUENCE "public"."servis_firma_servis_firma_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."servis_firma_servis_firma_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."servis_firma_servis_firma_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."servis_firma" TO "anon";
GRANT ALL ON TABLE "public"."servis_firma" TO "authenticated";
GRANT ALL ON TABLE "public"."servis_firma" TO "service_role";



GRANT ALL ON TABLE "public"."servis_firma_uzmanlik" TO "anon";
GRANT ALL ON TABLE "public"."servis_firma_uzmanlik" TO "authenticated";
GRANT ALL ON TABLE "public"."servis_firma_uzmanlik" TO "service_role";



GRANT ALL ON SEQUENCE "public"."servis_puan_puan_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."servis_puan_puan_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."servis_puan_puan_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."servis_puan" TO "anon";
GRANT ALL ON TABLE "public"."servis_puan" TO "authenticated";
GRANT ALL ON TABLE "public"."servis_puan" TO "service_role";



GRANT ALL ON SEQUENCE "public"."servis_sorumlusu_sorumlu_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."servis_sorumlusu_sorumlu_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."servis_sorumlusu_sorumlu_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."servis_sorumlusu" TO "anon";
GRANT ALL ON TABLE "public"."servis_sorumlusu" TO "authenticated";
GRANT ALL ON TABLE "public"."servis_sorumlusu" TO "service_role";



GRANT ALL ON SEQUENCE "public"."tedarikci_tedarikci_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."tedarikci_tedarikci_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."tedarikci_tedarikci_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."tedarikci" TO "anon";
GRANT ALL ON TABLE "public"."tedarikci" TO "authenticated";
GRANT ALL ON TABLE "public"."tedarikci" TO "service_role";



GRANT ALL ON SEQUENCE "public"."tedarikci_parca_tedarikci_parca_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."tedarikci_parca_tedarikci_parca_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."tedarikci_parca_tedarikci_parca_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."tedarikci_parca" TO "anon";
GRANT ALL ON TABLE "public"."tedarikci_parca" TO "authenticated";
GRANT ALL ON TABLE "public"."tedarikci_parca" TO "service_role";



GRANT ALL ON SEQUENCE "public"."tedarikci_puan_puan_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."tedarikci_puan_puan_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."tedarikci_puan_puan_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."tedarikci_puan" TO "anon";
GRANT ALL ON TABLE "public"."tedarikci_puan" TO "authenticated";
GRANT ALL ON TABLE "public"."tedarikci_puan" TO "service_role";



GRANT ALL ON SEQUENCE "public"."uretim_kaydi_uretim_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."uretim_kaydi_uretim_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."uretim_kaydi_uretim_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."uretim_kaydi" TO "anon";
GRANT ALL ON TABLE "public"."uretim_kaydi" TO "authenticated";
GRANT ALL ON TABLE "public"."uretim_kaydi" TO "service_role";



GRANT ALL ON TABLE "public"."v_dashboard_bakim_rapor" TO "anon";
GRANT ALL ON TABLE "public"."v_dashboard_bakim_rapor" TO "authenticated";
GRANT ALL ON TABLE "public"."v_dashboard_bakim_rapor" TO "service_role";



GRANT ALL ON TABLE "public"."v_parca_detay_listesi" TO "anon";
GRANT ALL ON TABLE "public"."v_parca_detay_listesi" TO "authenticated";
GRANT ALL ON TABLE "public"."v_parca_detay_listesi" TO "service_role";



GRANT ALL ON TABLE "public"."vardiya_saatleri" TO "anon";
GRANT ALL ON TABLE "public"."vardiya_saatleri" TO "authenticated";
GRANT ALL ON TABLE "public"."vardiya_saatleri" TO "service_role";



GRANT ALL ON SEQUENCE "public"."vardiya_saatleri_vardiya_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."vardiya_saatleri_vardiya_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."vardiya_saatleri_vardiya_id_seq" TO "service_role";



GRANT ALL ON TABLE "public"."view_dashboard_bakim_bekleyenler" TO "anon";
GRANT ALL ON TABLE "public"."view_dashboard_bakim_bekleyenler" TO "authenticated";
GRANT ALL ON TABLE "public"."view_dashboard_bakim_bekleyenler" TO "service_role";



GRANT ALL ON TABLE "public"."view_dashboard_kritik_uyarilar" TO "anon";
GRANT ALL ON TABLE "public"."view_dashboard_kritik_uyarilar" TO "authenticated";
GRANT ALL ON TABLE "public"."view_dashboard_kritik_uyarilar" TO "service_role";



GRANT ALL ON TABLE "public"."view_dashboard_makine_masraf_detayli" TO "anon";
GRANT ALL ON TABLE "public"."view_dashboard_makine_masraf_detayli" TO "authenticated";
GRANT ALL ON TABLE "public"."view_dashboard_makine_masraf_detayli" TO "service_role";



GRANT ALL ON TABLE "public"."view_dashboard_masraf_analizi" TO "anon";
GRANT ALL ON TABLE "public"."view_dashboard_masraf_analizi" TO "authenticated";
GRANT ALL ON TABLE "public"."view_dashboard_masraf_analizi" TO "service_role";



GRANT ALL ON TABLE "public"."view_garanti_firmalari" TO "anon";
GRANT ALL ON TABLE "public"."view_garanti_firmalari" TO "authenticated";
GRANT ALL ON TABLE "public"."view_garanti_firmalari" TO "service_role";



GRANT ALL ON TABLE "public"."view_makineler" TO "anon";
GRANT ALL ON TABLE "public"."view_makineler" TO "authenticated";
GRANT ALL ON TABLE "public"."view_makineler" TO "service_role";



GRANT ALL ON TABLE "public"."view_operator_makine_ozeti" TO "anon";
GRANT ALL ON TABLE "public"."view_operator_makine_ozeti" TO "authenticated";
GRANT ALL ON TABLE "public"."view_operator_makine_ozeti" TO "service_role";



GRANT ALL ON TABLE "public"."view_teknisyen_bakim_ozeti" TO "anon";
GRANT ALL ON TABLE "public"."view_teknisyen_bakim_ozeti" TO "authenticated";
GRANT ALL ON TABLE "public"."view_teknisyen_bakim_ozeti" TO "service_role";



GRANT ALL ON TABLE "public"."vw_parca_alim_gecmisi" TO "anon";
GRANT ALL ON TABLE "public"."vw_parca_alim_gecmisi" TO "authenticated";
GRANT ALL ON TABLE "public"."vw_parca_alim_gecmisi" TO "service_role";









ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "service_role";































