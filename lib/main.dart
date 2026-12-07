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
    header.setUint32(12, 0x666d7420, Endian.
