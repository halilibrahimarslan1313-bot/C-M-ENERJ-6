import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:image_picker/image_picker.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const CimEnerjiApp());
}

class CimEnerjiApp extends StatelessWidget {
  const CimEnerjiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'CİM ENERJİ - Aslan',
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: SahaTema.arkaPlan,
        colorScheme: const ColorScheme.dark(
          primary: SahaTema.vurguAna,
          secondary: SahaTema.aktifMavi,
          surface: SahaTema.kartYuzey,
        ),
      ),
      home: const RobotSahaKontrolEkrani(),
    );
  }
}

class SahaTema {
  static const Color arkaPlan = Color(0xFF081120);
  static const Color kartYuzey = Color(0xFF0F1E36);
  static const Color butonPasif = Color(0xFF15294A);
  static const Color kenarlik = Color(0xFF234170);
  static const Color vurguAcik = Color(0xFFBAE6FD);
  static const Color vurguAna = Color(0xFF38BDF8);
  static const Color aktifMavi = Color(0xFF1D4ED8);
  static const Color aktifKenar = Color(0xFF60A5FA);
  static const Color uyariKirmizi = Color(0xFFB91C1C);
  static const Color yaziAna = Color(0xFFF0F9FF);
  static const Color yaziIkincil = Color(0xFF93C5FD);
}

class WifiAgBilgisi {
  final String ssid;
  final int level;
  final String capabilities;

  WifiAgBilgisi({
    required this.ssid,
    required this.level,
    required this.capabilities,
  });
}

class RobotSahaKontrolEkrani extends StatefulWidget {
  const RobotSahaKontrolEkrani({super.key});

  @override
  State<RobotSahaKontrolEkrani> createState() => _RobotSahaKontrolEkraniState();
}

class _RobotSahaKontrolEkraniState extends State<RobotSahaKontrolEkrani>
    with WidgetsBindingObserver {
  static const MethodChannel _wifiChannel = MethodChannel('cim_enerji/wifi');

  WebSocketChannel? _channel;
  StreamSubscription? _wsSubscription;
  int _baglantiOturumId = 0;

  final AudioPlayer _alarmPlayer = AudioPlayer();
  late final Uint8List _tuuAlarmWavBytes;
  final TextEditingController _ipController =
      TextEditingController(text: "192.168.4.1:81");
  File? _ozelAslanFoto;

  bool _espBagli = false;
  bool _baglaniyor = false;
  bool _dialogAcik = false;
  String _bagliWifiAdi = "Bağlı Değil";
  bool _kontrolSayfasi = false;

  List<WifiAgBilgisi> _bulunanWifiler = [];
  bool _wifiTaraniyor = false;

  int? _gercekPil;
  bool _espAktif = false;
  bool _btsSolAktif = false;
  bool _btsSagAktif = false;
  bool _fircaSuAktif = false;
  bool _onLazerAlarm = false;
  bool _arkaLazerAlarm = false;
  String _espSurusModu = "DUR";
  String _espHizKademesi = "";

  int _calismaSaniyesi = 0;
  DateTime? _sonVeriZamani;
  Timer? _saatVeWatchdogTimer;
  Timer? _sesDonguTimer;
  String _durumMesaji = "Bağlantı bekleniyor — 'Bağlan' tuşuna dokunun";

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tuuAlarmWavBytes = _tuuTuuTuuSesOlustur();
    _izinleriIste();

    _saatVeWatchdogTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_espBagli) {
        if (_sonVeriZamani != null &&
            DateTime.now().difference(_sonVeriZamani!).inSeconds > 5) {
          _tumSistemiSifirla("ESP32 veri akışı kesildi (Zaman aşımı)");
          return;
        }
        setState(() => _calismaSaniyesi++);
      }
    });
  }

  Future<void> _izinleriIste() async {
    try {
      await _wifiChannel.invokeMethod('requestPermissions');
    } catch (_) {}
  }

  Uint8List _tuuTuuTuuSesOlustur() {
    const int sampleRate = 22050;
    final List<int> pcm = [];
    for (int b = 0; b < 3; b++) {
      for (int i = 0; i < (sampleRate * 0.20).toInt(); i++) {
        final int val = (28000 * sin(2 * pi * 780 * i / sampleRate)).toInt();
        pcm.add(val & 0xFF);
        pcm.add((val >> 8) & 0xFF);
      }
      for (int i = 0; i < (sampleRate * 0.11).toInt(); i++) {
        pcm.add(0);
        pcm.add(0);
      }
    }
    final int dataSize = pcm.length;
    final ByteData header = ByteData(44);
    header.setUint32(0, 0x52494646, Endian.big);
    header.setUint32(4, 36 + dataSize, Endian.little);
    header.setUint32(8, 0x57415645, Endian.big);
    header.setUint32(12, 0x666d7420, Endian.big);
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, 1, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, sampleRate * 2, Endian.little);
    header.setUint16(32, 2, Endian.little);
    header.setUint16(34, 16, Endian.little);
    header.setUint32(36, 0x64617461, Endian.big);
    header.setUint32(40, dataSize, Endian.little);

    final out = BytesBuilder();
    out.add(header.buffer.asUint8List());
    out.add(pcm);
    return out.toBytes();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saatVeWatchdogTimer?.cancel();
    _sesDonguTimer?.cancel();
    _baglantiOturumId++;
    _wsSubscription?.cancel();
    try {
      _channel?.sink.close();
    } catch (_) {}
    _ipController.dispose();
    _alarmPlayer.dispose();
    super.dispose();
  }

  Future<void> _eskiSoketiKapat() async {
    _baglantiOturumId++;
    final eskiSub = _wsSubscription;
    _wsSubscription = null;
    final eskiCh = _channel;
    _channel = null;

    if (eskiSub != null) {
      try {
        await eskiSub.cancel();
      } catch (_) {}
    }
    if (eskiCh != null) {
      try {
        await eskiCh.sink.close();
      } catch (_) {}
    }
  }

  Future<void> _tuuTuuTuuCal() async {
    if (!mounted) return;
    try {
      await _alarmPlayer.stop();
      await _alarmPlayer.play(BytesSource(_tuuAlarmWavBytes));
      HapticFeedback.heavyImpact();
    } catch (_) {}
  }

  void _lazerDurumuGuncelle(bool onLazer, bool arkaLazer) {
    if (!mounted) return;
    final alarmVar = onLazer || arkaLazer;
    final oncekiAlarm = _onLazerAlarm || _arkaLazerAlarm;

    setState(() {
      _onLazerAlarm = onLazer;
      _arkaLazerAlarm = arkaLazer;
    });

    if (alarmVar && !oncekiAlarm) {
      _tuuTuuTuuCal();
      _sesDonguTimer?.cancel();
      _sesDonguTimer = Timer.periodic(const Duration(milliseconds: 1400), (_) {
        if (!mounted) {
          _sesDonguTimer?.cancel();
          return;
        }
        if (_onLazerAlarm || _arkaLazerAlarm) {
          _tuuTuuTuuCal();
        } else {
          _sesDonguTimer?.cancel();
        }
      });
    } else if (!alarmVar) {
      _sesDonguTimer?.cancel();
      _alarmPlayer.stop();
    }
  }

  Future<void> _aslanLogoSec() async {
    final picker = ImagePicker();
    final secilen =
        await picker.pickImage(source: ImageSource.gallery, maxWidth: 512);
    if (!mounted) return;
    if (secilen != null) {
      setState(() => _ozelAslanFoto = File(secilen.path));
    }
  }

  Future<void> _etraftakiWifileriTara(
      [void Function(void Function())? modalGuncelle]) async {
    if (!mounted) return;
    setState(() => _wifiTaraniyor = true);
    if (modalGuncelle != null && _dialogAcik) modalGuncelle(() {});

    try {
      await _wifiChannel.invokeMethod('requestPermissions');
      await Future.delayed(const Duration(milliseconds: 500));
      final List<dynamic>? hamSonuc =
          await _wifiChannel.invokeMethod('scanWifi');

      if (hamSonuc != null) {
        final Map<String, WifiAgBilgisi> tekil = {};
        for (final item in hamSonuc) {
          final map = Map<String, dynamic>.from(item as Map);
          final ssid = (map['ssid'] ?? '').toString().trim();
          final level = (map['level'] as num?)?.toInt() ?? -90;
          final cap = (map['capabilities'] ?? '').toString();
          if (ssid.isEmpty) continue;
          if (!tekil.containsKey(ssid) || level > tekil[ssid]!.level) {
            tekil[ssid] =
                WifiAgBilgisi(ssid: ssid, level: level, capabilities: cap);
          }
        }

        final sirali = tekil.values.toList()
          ..sort((a, b) {
            final aRobot = a.ssid.toLowerCase().contains('cim') ||
                a.ssid.toLowerCase().contains('arslan') ||
                a.ssid.toLowerCase().contains('esp');
            final bRobot = b.ssid.toLowerCase().contains('cim') ||
                b.ssid.toLowerCase().contains('arslan') ||
                b.ssid.toLowerCase().contains('esp');
            if (aRobot && !bRobot) return -1;
            if (!aRobot && bRobot) return 1;
            return b.level.compareTo(a.level);
          });

        if (mounted) {
          setState(() => _bulunanWifiler = sirali);
        }
      }
    } catch (_) {}

    if (mounted) {
      setState(() => _wifiTaraniyor = false);
      if (modalGuncelle != null && _dialogAcik) modalGuncelle(() {});
    }
  }

  Future<void> _wifiVeEspBaglan(String ssid, String sifre) async {
    await _eskiSoketiKapat();
    if (!mounted) return;

    setState(() {
      _baglaniyor = true;
      _durumMesaji = "'$ssid' Wi-Fi ağına şifre ile bağlanılıyor...";
    });

    try {
      final bool? baglandi = await _wifiChannel.invokeMethod('connectWifi', {
        'ssid': ssid,
        'password': sifre,
      });

      if (!mounted) return;
      if (baglandi != true) {
        _tumSistemiSifirla(
            "'$ssid' Wi-Fi bağlantısı reddedildi veya şifre hatalı");
        return;
      }

      setState(() {
        _bagliWifiAdi = ssid;
        _durumMesaji = "'$ssid' bağlandı — ESP32 soketi açılıyor...";
      });

      await Future.delayed(const Duration(milliseconds: 900));
      await _espSoketineBaglan(ssid);
    } catch (_) {
      if (mounted) {
        _tumSistemiSifirla("'$ssid' Wi-Fi bağlantısı kurulamadı");
      }
    }
  }

  Future<void> _espSoketineBaglan(String aktifSsid) async {
    await _eskiSoketiKapat();
    if (!mounted) return;

    final int oturumId = _baglantiOturumId;
    final String hedefAdres = _ipController.text.trim().isEmpty
        ? "192.168.4.1:81"
        : _ipController.text.trim();

    setState(() {
      _baglaniyor = true;
      _durumMesaji = "$aktifSsid ➔ ws://$hedefAdres bağlanıyor...";
    });

    try {
      final soket = WebSocketChannel.connect(Uri.parse('ws://$hedefAdres'));
      await soket.ready.timeout(const Duration(seconds: 5));

      if (!mounted || oturumId != _baglantiOturumId) {
        try {
          await soket.sink.close();
        } catch (_) {}
        return;
      }

      _channel = soket;
      setState(() {
        _espBagli = true;
        _baglaniyor = false;
        _espAktif = true;
        _bagliWifiAdi = aktifSsid;
        _calismaSaniyesi = 0;
        _sonVeriZamani = DateTime.now();
        _durumMesaji = "Bağlandı ($aktifSsid) — Tüm komutlar aktif";
      });

      soket.sink.add("DURUM_SOR");

      _wsSubscription = soket.stream.listen(
        (hamVeri) {
          if (!mounted || oturumId != _baglantiOturumId) return;
          _sonVeriZamani = DateTime.now();
          try {
            final veri = jsonDecode(hamVeri);
            setState(() {
              _espBagli = true;
              if (veri.containsKey('pil')) {
                _gercekPil = (veri['pil'] as num).toInt();
              }
              if (veri.containsKey('esp')) _espAktif = veri['esp'] == true;
              if (veri.containsKey('bts_sol')) {
                _btsSolAktif = veri['bts_sol'] == true;
              }
              if (veri.containsKey('bts_sag')) {
                _btsSagAktif = veri['bts_sag'] == true;
              }
              if (veri.containsKey('firca_su')) {
                _fircaSuAktif = veri['firca_su'] == true;
              }
              if (veri.containsKey('mod')) {
                _espSurusModu = veri['mod'].toString();
              }
              if (veri.containsKey('hiz')) {
                _espHizKademesi = veri['hiz'].toString();
              }
              _durumMesaji = "Canlı Bağlantı: $_bagliWifiAdi";
            });

            if (veri.containsKey('on_lazer') ||
                veri.containsKey('arka_lazer')) {
              _lazerDurumuGuncelle(
                veri['on_lazer'] == true,
                veri['arka_lazer'] == true,
              );
            }
          } catch (_) {
            if (mounted && oturumId == _baglantiOturumId) {
              setState(() => _durumMesaji = "ESP32: $hamVeri");
            }
          }
        },
        onDone: () {
          if (!mounted || oturumId != _baglantiOturumId) return;
          _tumSistemiSifirla("ESP32 bağlantısı kapandı");
        },
        onError: (_) {
          if (!mounted || oturumId != _baglantiOturumId) return;
          _tumSistemiSifirla("ESP32 iletişim hatası");
        },
      );
    } catch (_) {
      if (!mounted || oturumId != _baglantiOturumId) return;
      _tumSistemiSifirla(
          "'$aktifSsid' ağına bağlanıldı fakat ESP32 (ws://$hedefAdres) yanıt vermedi");
    }
  }

  Future<void> _baglantiyiKes() async {
    await _eskiSoketiKapat();
    try {
      await _wifiChannel.invokeMethod('disconnectWifi');
    } catch (_) {}
    _tumSistemiSifirla("Bağlantı kullanıcı tarafından kesildi");
  }

  void _tumSistemiSifirla(String sebep) {
    if (!mounted) return;
    _sesDonguTimer?.cancel();
    _alarmPlayer.stop();
    setState(() {
      _espBagli = false;
      _baglaniyor = false;
      _bagliWifiAdi = "Bağlı Değil";
      _gercekPil = null;
      _espAktif = false;
      _btsSolAktif = false;
      _btsSagAktif = false;
      _fircaSuAktif = false;
      _onLazerAlarm = false;
      _arkaLazerAlarm = false;
      _espSurusModu = "DUR";
      _espHizKademesi = "";
      _durumMesaji = sebep;
    });
  }

  void _komutGonder(String komut) {
    if (!mounted) return;
    if (!_espBagli || _channel == null) {
      HapticFeedback.vibrate();
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              "Önce 'Bağlan' tuşundan Wi-Fi seçip bağlanın! ('$komut' gönderilmedi)"),
          backgroundColor: SahaTema.uyariKirmizi,
          duration: const Duration(seconds: 2),
        ),
      );
      setState(() => _durumMesaji = "BAĞLANTI YOK: $komut engellendi");
      return;
    }

    try {
      _channel!.sink.add(komut);
      setState(
          () => _durumMesaji = "[$_bagliWifiAdi] ➔ $komut komutu yollandı");
    } catch (_) {
      _tumSistemiSifirla("Komut gönderilirken bağlantı koptu");
    }
  }

  void _ortakSurusKomutu(String hedefMod) {
    if (_espSurusModu == hedefMod) {
      _komutGonder("DUR");
    } else {
      _komutGonder(hedefMod);
    }
  }

  void _wifiSifrePenceresiAc(String varsayilanSsid,
      {bool adDuzenlenebilir = false}) {
    final ssidCtrl = TextEditingController(text: varsayilanSsid);
    final sifreCtrl = TextEditingController();
    bool sifreGizli = true;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setPassState) => AlertDialog(
          backgroundColor: SahaTema.kartYuzey,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: SahaTema.vurguAna, width: 1.3),
          ),
          title: Row(
            children: [
              const Icon(Icons.wifi_lock, color: SahaTema.vurguAna),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  adDuzenlenebilir ? "Wi-Fi Ağına Bağlan" : varsayilanSsid,
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: SahaTema.vurguAcik),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (adDuzenlenebilir) ...[
                TextField(
                  controller: ssidCtrl,
                  style: const TextStyle(fontSize: 14, color: SahaTema.yaziAna),
                  decoration: InputDecoration(
                    labelText: "Wi-Fi Ağ Adı (SSID)",
                    filled: true,
                    fillColor: SahaTema.butonPasif,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              const Text(
                "Wi-Fi şifresini girip bağlanın:",
                style: TextStyle(fontSize: 12, color: SahaTema.yaziIkincil),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: sifreCtrl,
                obscureText: sifreGizli,
                autofocus: true,
                style: const TextStyle(fontSize: 15, color: SahaTema.yaziAna),
                decoration: InputDecoration(
                  labelText: "Wi-Fi Şifresi",
                  hintText: "Örn: 12345678",
                  filled: true,
                  fillColor: SahaTema.butonPasif,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10)),
                  suffixIcon: IconButton(
                    icon: Icon(
                        sifreGizli ? Icons.visibility : Icons.visibility_off,
                        color: SahaTema.vurguAna),
                    onPressed: () =>
                        setPassState(() => sifreGizli = !sifreGizli),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _ipController,
                style:
                    const TextStyle(fontSize: 12, color: SahaTema.yaziIkincil),
                decoration: InputDecoration(
                  labelText: "ESP32 Soket Adresi",
                  isDense: true,
                  filled: true,
                  fillColor: SahaTema.butonPasif,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text("İptal",
                  style: TextStyle(color: SahaTema.yaziIkincil)),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.check_circle_outline, size: 18),
              label: const Text("Bağlan",
                  style: TextStyle(fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: SahaTema.aktifMavi,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () {
                final secilenAd = ssidCtrl.text.trim();
                final girilenSifre = sifreCtrl.text.trim();
                if (secilenAd.isEmpty) return;
                Navigator.of(ctx).pop();
                _wifiVeEspBaglan(secilenAd, girilenSifre);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _wifiListesiPenceresiAc() {
    if (_dialogAcik) return;
    _dialogAcik = true;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          if (_bulunanWifiler.isEmpty && !_wifiTaraniyor) {
            Future.microtask(() => _etraftakiWifileriTara(setModalState));
          }

          return AlertDialog(
            backgroundColor: SahaTema.kartYuzey,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: SahaTema.kenarlik, width: 1.3),
            ),
            title: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.wifi_tethering,
                        color: SahaTema.vurguAna, size: 22),
                    SizedBox(width: 8),
                    Text("Etraftaki Wi-Fi Ağları",
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: SahaTema.vurguAcik)),
                  ],
                ),
                IconButton(
                  icon: _wifiTaraniyor
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: SahaTema.vurguAna),
                        )
                      : const Icon(Icons.refresh, color: SahaTema.vurguAna),
                  onPressed: _wifiTaraniyor
                      ? null
                      : () => _etraftakiWifileriTara(setModalState),
                ),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_wifiTaraniyor)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Column(
                        children: [
                          CircularProgressIndicator(color: SahaTema.vurguAna),
                          SizedBox(height: 10),
                          Text("Etraftaki Wi-Fi ağları taranıyor...",
                              style: TextStyle(
                                  fontSize: 12, color: SahaTema.yaziIkincil)),
                        ],
                      ),
                    )
                  else if (_bulunanWifiler.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: Text(
                        "Yakında Wi-Fi ağı görünmedi. Telefonun Konum (GPS) ve Wi-Fi özelliğini açıp yenileyin veya aşağıdan ağ adını girin.",
                        textAlign: TextAlign.center,
                        style:
                            TextStyle(fontSize: 12, color: SahaTema.yaziIkincil),
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 250),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _bulunanWifiler.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (_, index) {
                          final ag = _bulunanWifiler[index];
                          final robotMu = ag.ssid.toLowerCase().contains('cim') ||
                              ag.ssid.toLowerCase().contains('arslan') ||
                              ag.ssid.toLowerCase().contains('esp');
                          final aktifMi = _espBagli && _bagliWifiAdi == ag.ssid;

                          return InkWell(
                            borderRadius: BorderRadius.circular(11),
                            onTap: () {
                              Navigator.of(ctx).pop();
                              _wifiSifrePenceresiAc(ag.ssid);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 11),
                              decoration: BoxDecoration(
                                color: aktifMi
                                    ? SahaTema.aktifMavi
                                    : SahaTema.butonPasif,
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: aktifMi
                                      ? SahaTema.aktifKenar
                                      : (robotMu
                                          ? SahaTema.vurguAna
                                          : SahaTema.kenarlik),
                                  width: robotMu ? 1.4 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    ag.level > -60
                                        ? Icons.wifi
                                        : (ag.level > -75
                                            ? Icons.wifi_2_bar
                                            : Icons.wifi_1_bar),
                                    color: robotMu
                                        ? SahaTema.vurguAna
                                        : SahaTema.yaziIkincil,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          ag.ssid,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                            color: robotMu
                                                ? SahaTema.vurguAcik
                                                : SahaTema.yaziAna,
                                          ),
                                        ),
                                        Text(
                                          aktifMi
                                              ? "Bağlı — Komutlar buraya gidiyor"
                                              : "Sinyal: ${ag.level} dBm • Şifre ile bağlan",
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: SahaTema.yaziIkincil),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(Icons.lock_outline,
                                      size: 17, color: SahaTema.vurguAna),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.edit,
                          size: 16, color: SahaTema.vurguAna),
                      label: const Text("Wi-Fi Adını Elle Gir",
                          style: TextStyle(color: SahaTema.vurguAcik)),
                      style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: SahaTema.kenarlik)),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _wifiSifrePenceresiAc("CimEnerji_Arslan",
                            adDuzenlenebilir: true);
                      },
                    ),
                  ),
                  if (_espBagli) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.link_off, size: 17),
                        label: const Text("Mevcut Bağlantıyı Kes"),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: SahaTema.uyariKirmizi,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _baglantiyiKes();
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      _dialogAcik = false;
    });
  }

  Widget _aslanMadalyonu() {
    return GestureDetector(
      onTap: _aslanLogoSec,
      child: Container(
        width: 64,
        height: 64,
        padding: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [SahaTema.vurguAcik, SahaTema.vurguAna, SahaTema.aktifMavi],
          ),
          boxShadow: [
            BoxShadow(
              color: SahaTema.vurguAna.withOpacity(0.35),
              blurRadius: 12,
              spreadRadius: 1,
            ),
          ],
        ),
        child: Container(
          padding: const EdgeInsets.all(2),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: SahaTema.arkaPlan,
          ),
          child: ClipOval(
            child: _ozelAslanFoto != null
                ? Image.file(_ozelAslanFoto!,
                    fit: BoxFit.cover, width: 58, height: 58)
                : Image.asset(
                    'assets/aslan.jpg',
                    fit: BoxFit.cover,
                    width: 58,
                    height: 58,
                    errorBuilder: (_, __, ___) => const Icon(Icons.pets,
                        color: SahaTema.vurguAna, size: 34),
                  ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFF142A4F), SahaTema.kartYuzey],
                  ),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                      color: SahaTema.vurguAna.withOpacity(0.5), width: 1.2),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _aslanMadalyonu(),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ShaderMask(
                              shaderCallback: (bounds) => const LinearGradient(
                                colors: [
                                  SahaTema.vurguAcik,
                                  SahaTema.vurguAna,
                                  SahaTema.vurguAcik
                                ],
                              ).createShader(bounds),
                              child: const Text(
                                "CİM ENERJİ",
                                style: TextStyle(
                                  fontSize: 23,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.8,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Container(
                                    width: 18,
                                    height: 1.5,
                                    color: SahaTema.vurguAna),
                                const SizedBox(width: 6),
                                const Text(
                                  '“ASLAN” OTONOM SİSTEM',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.1,
                                    color: SahaTema.vurguAcik,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            icon: _baglaniyor
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.wifi, size: 17),
                            label: Text(
                              _baglaniyor
                                  ? "Bağlanıyor..."
                                  : (_espBagli ? "Bağlı" : "Bağlan"),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 14),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _espBagli
                                  ? SahaTema.aktifMavi
                                  : SahaTema.butonPasif,
                              foregroundColor: SahaTema.yaziAna,
                              side: BorderSide(
                                color: _espBagli
                                    ? SahaTema.aktifKenar
                                    : SahaTema.vurguAna.withOpacity(0.75),
                                width: 1.3,
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11)),
                            ),
                            onPressed:
                                _baglaniyor ? null : _wifiListesiPenceresiAc,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton.icon(
                            icon: Icon(
                                _kontrolSayfasi
                                    ? Icons.dashboard_rounded
                                    : Icons.gamepad_rounded,
                                size: 17),
                            label: Text(
                              _kontrolSayfasi ? "Ana Ekran" : "Kontrol",
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 14),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _kontrolSayfasi
                                  ? SahaTema.aktifMavi
                                  : SahaTema.butonPasif,
                              foregroundColor: SahaTema.yaziAna,
                              side: BorderSide(
                                color: _kontrolSayfasi
                                    ? SahaTema.aktifKenar
                                    : SahaTema.kenarlik,
                                width: 1.3,
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11)),
                            ),
                            onPressed: () => setState(
                                () => _kontrolSayfasi = !_kontrolSayfasi),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _telemetriKutu(
                      "Pil Seviyesi",
                      (_espBagli && _gercekPil != null)
                          ? "%$_gercekPil"
                          : "-- %",
                      Icons.battery_charging_full,
                      (_espBagli && _gercekPil != null)
                          ? SahaTema.vurguAna
                          : SahaTema.yaziIkincil,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _telemetriKutu(
                      "Çalışma Süresi",
                      "${(_calismaSaniyesi ~/ 60).toString().padLeft(2, '0')}:${(_calismaSaniyesi % 60).toString().padLeft(2, '0')}",
                      Icons.timer_outlined,
                      _espBagli ? SahaTema.vurguAna : SahaTema.yaziIkincil,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                  child: _kontrolSayfasi
                      ? _kontrolSayfasiWidget()
                      : _anaEkranWidget()),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
                decoration: BoxDecoration(
                  color: SahaTema.kartYuzey,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: _espBagli
                        ? SahaTema.aktifKenar.withOpacity(0.5)
                        : SahaTema.kenarlik,
                  ),
                ),
                child: Text(
                  "Wi-Fi: $_bagliWifiAdi  |  $_durumMesaji",
                  style: TextStyle(
                    fontSize: 11,
                    color: _espBagli ? SahaTema.vurguAcik : SahaTema.yaziIkincil,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _telemetriKutu(
      String baslik, String deger, IconData ikon, Color renk) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: SahaTema.kartYuzey,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: SahaTema.kenarlik),
      ),
      child: Row(
        children: [
          Icon(ikon, color: renk, size: 25),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(baslik,
                  style: const TextStyle(
                      fontSize: 11,
                      color: SahaTema.yaziIkincil,
                      fontWeight: FontWeight.w600)),
              Text(deger,
                  style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: SahaTema.yaziAna)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _anaEkranWidget() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: SahaTema.kartYuzey,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: SahaTema.kenarlik),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text("Robot Anlık Durum",
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: SahaTema.vurguAcik)),
                  Text(
                    _espBagli ? "WI-FI CANLI" : "BAĞLI DEĞİL",
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color:
                          _espBagli ? SahaTema.vurguAna : SahaTema.yaziIkincil,
                    ),
                  ),
                ],
              ),
              const Divider(color: SahaTema.kenarlik, height: 14),
              _durumSatiri("ESP32", _espAktif),
              const SizedBox(height: 7),
              _durumSatiri("BTS Sol Motor", _btsSolAktif),
              const SizedBox(height: 7),
              _durumSatiri("BTS Sağ Motor", _btsSagAktif),
              const SizedBox(height: 7),
              _durumSatiri("Fırça ve Su", _fircaSuAktif),
            ],
          ),
        ),
        Row(
          children: [
            Expanded(
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _fircaSuAktif
                      ? SahaTema.aktifMavi
                      : SahaTema.butonPasif,
                  foregroundColor:
                      _espBagli ? SahaTema.yaziAna : SahaTema.yaziIkincil,
                  padding: const EdgeInsets.symmetric(vertical: 17),
                  side: BorderSide(
                    color: _fircaSuAktif
                        ? SahaTema.aktifKenar
                        : SahaTema.kenarlik,
                    width: 1.4,
                  ),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => _komutGonder("FIRCA_SU_BASLAT"),
                child: Text(
                  _fircaSuAktif
                      ? "Fırça ve Su\n(Çalışıyor)"
                      : "Fırça ve Su\nÇalıştır",
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: SahaTema.butonPasif,
                  foregroundColor:
                      _espBagli ? SahaTema.yaziAna : SahaTema.yaziIkincil,
                  padding: const EdgeInsets.symmetric(vertical: 17),
                  side:
                      BorderSide(color: SahaTema.uyariKirmizi.withOpacity(0.75)),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => _komutGonder("FIRCA_SU_DURDUR"),
                child: const Text(
                  "Fırça ve Su\nDurdur",
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ),
            ),
          ],
        ),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: SahaTema.kartYuzey,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: (_onLazerAlarm || _arkaLazerAlarm)
                  ? const Color(0xFFF87171)
                  : SahaTema.kenarlik,
              width: (_onLazerAlarm || _arkaLazerAlarm) ? 1.8 : 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(child: _lazerKutu("Ön Lazer", _onLazerAlarm)),
              const SizedBox(width: 10),
              Expanded(child: _lazerKutu("Arka Lazer", _arkaLazerAlarm)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _lazerKutu(String baslik, bool alarmVar) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        color: alarmVar ? SahaTema.uyariKirmizi : SahaTema.butonPasif,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: alarmVar ? const Color(0xFFFCA5A5) : SahaTema.kenarlik,
          width: alarmVar ? 2 : 1,
        ),
      ),
      child: Column(
        children: [
          Text(baslik,
              style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: SahaTema.yaziAna)),
          const SizedBox(height: 3),
          Text(
            !_espBagli
                ? "ESP32 Bekleniyor"
                : (alarmVar ? "ALGILADI! (TÜÜ TÜÜ TÜÜ)" : "Normal"),
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: !_espBagli
                  ? SahaTema.yaziIkincil
                  : (alarmVar ? const Color(0xFFFEF08A) : SahaTema.vurguAna),
            ),
          ),
        ],
      ),
    );
  }

  Widget _durumSatiri(String isim, bool aktifMi) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text("$isim  ➔",
            style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: SahaTema.yaziAna)),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: aktifMi
                ? SahaTema.aktifMavi.withOpacity(0.45)
                : SahaTema.butonPasif,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
                color: aktifMi ? SahaTema.aktifKenar : SahaTema.kenarlik),
          ),
          child: Text(
            aktifMi ? "Çalışıyor" : "Çalışmıyor",
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: aktifMi ? SahaTema.vurguAcik : SahaTema.yaziIkincil,
            ),
          ),
        ),
      ],
    );
  }

  Widget _kontrolSayfasiWidget() {
    bool devamAktif = _espSurusModu == "OTONOM";
    bool ortakIleriAktif = _espSurusModu == "ORTAK_ILERI";
    bool ortakGeriAktif = _espSurusModu == "ORTAK_GERI";

    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Expanded(
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: SahaTema.uyariKirmizi,
                  foregroundColor: SahaTema.yaziAna,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => _komutGonder("STOP"),
                child: const Text("STOP",
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      devamAktif ? SahaTema.aktifMavi : SahaTema.butonPasif,
                  foregroundColor:
                      _espBagli ? SahaTema.yaziAna : SahaTema.yaziIkincil,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  side: BorderSide(
                      color:
                          devamAktif ? SahaTema.aktifKenar : SahaTema.kenarlik,
                      width: 1.4),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => _komutGonder("DEVAM_BASLAT"),
                child: Text(
                  devamAktif ? "Devam (Aktif)" : "Devam",
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: SahaTema.kartYuzey,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: SahaTema.kenarlik),
                ),
                child: Column(
                  children: [
                    const Text("Sol Motor",
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            color: SahaTema.vurguAcik)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _motorButon(
                            "İleri", Icons.arrow_drop_up_rounded, "SOL_ILERI", true),
                        const SizedBox(width: 6),
                        _motorButon(
                            "Geri", Icons.arrow_drop_down_rounded, "SOL_GERI", false),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: SahaTema.kartYuzey,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: SahaTema.kenarlik),
                ),
                child: Column(
                  children: [
                    const Text("Sağ Motor",
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            color: SahaTema.vurguAcik)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _motorButon(
                            "İleri", Icons.arrow_drop_up_rounded, "SAG_ILERI", true),
                        const SizedBox(width: 6),
                        _motorButon(
                            "Geri", Icons.arrow_drop_down_rounded, "SAG_GERI", false),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
          decoration: BoxDecoration(
            color: SahaTema.kartYuzey,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: SahaTema.kenarlik),
          ),
          child: Column(
            children: [
              const Text("Ortak Buton",
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: SahaTema.yaziIkincil)),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ortakIleriAktif
                        ? SahaTema.aktifMavi
                        : SahaTema.butonPasif,
                    foregroundColor:
                        _espBagli ? SahaTema.yaziAna : SahaTema.yaziIkincil,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    side: BorderSide(
                        color: ortakIleriAktif
                            ? SahaTema.aktifKenar
                            : SahaTema.kenarlik),
                    shape: const RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.vertical(top: Radius.circular(12)),
                    ),
                  ),
                  onPressed: () => _ortakSurusKomutu("ORTAK_ILERI"),
                  child: Column(
                    children: [
                      const Icon(Icons.keyboard_arrow_up_rounded, size: 24),
                      Text(ortakIleriAktif ? "İleri (Aktif)" : "İleri",
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 15)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ortakGeriAktif
                        ? SahaTema.aktifMavi
                        : SahaTema.butonPasif,
                    foregroundColor:
                        _espBagli ? SahaTema.yaziAna : SahaTema.yaziIkincil,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    side: BorderSide(
                        color: ortakGeriAktif
                            ? SahaTema.aktifKenar
                            : SahaTema.kenarlik),
                    shape: const RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.vertical(bottom: Radius.circular(12)),
                    ),
                  ),
                  onPressed: () => _ortakSurusKomutu("ORTAK_GERI"),
                  child: Column(
                    children: [
                      Text(ortakGeriAktif ? "Geri (Aktif)" : "Geri",
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 15)),
                      const Icon(Icons.keyboard_arrow_down_rounded, size: 24),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Row(
          children: [
            _hizButonu("Hız Max", "MAX"),
            const SizedBox(width: 8),
            _hizButonu("Hız Orta", "ORTA"),
            const SizedBox(width: 8),
            _hizButonu("Hız Düşük", "DUSUK"),
          ],
        ),
      ],
    );
  }

  Widget _motorButon(String etiket, IconData ikon, String komut, bool ustOk) {
    bool aktif = _espSurusModu == komut;
    return Expanded(
      child: GestureDetector(
        onTapDown: (_) => _komutGonder(komut),
        onTapUp: (_) => _komutGonder("DUR"),
        onTapCancel: () => _komutGonder("DUR"),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: aktif ? SahaTema.aktifMavi : SahaTema.butonPasif,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: aktif ? SahaTema.aktifKenar : SahaTema.kenarlik),
          ),
          child: Column(
            children: [
              if (ustOk)
                Icon(ikon,
                    size: 22,
                    color:
                        _espBagli ? SahaTema.vurguAna : SahaTema.yaziIkincil),
              Text(
                etiket,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                  color: _espBagli ? SahaTema.yaziAna : SahaTema.yaziIkincil,
                ),
              ),
              if (!ustOk)
                Icon(ikon,
                    size: 22,
                    color:
                        _espBagli ? SahaTema.vurguAcik : SahaTema.yaziIkincil),
            ],
          ),
        ),
      ),
    );
  }

  Widget _hizButonu(String etiket, String kod) {
    bool aktif = _espBagli && _espHizKademesi == kod;
    return Expanded(
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: aktif ? SahaTema.aktifMavi : SahaTema.butonPasif,
          foregroundColor: _espBagli ? SahaTema.yaziAna : SahaTema.yaziIkincil,
          padding: const EdgeInsets.symmetric(vertical: 14),
          side: BorderSide(
              color: aktif ? SahaTema.aktifKenar : SahaTema.kenarlik),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onPressed: () => _komutGonder("HIZ_$kod"),
        child: Text(etiket,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
      ),
    );
  }
}
