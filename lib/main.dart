import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:emailjs/emailjs.dart' as emailjs;
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:async';
// Firebase Imports
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'firebase_options.dart';

void main() async {
  // Ensure Flutter is initialized
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Firebase
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Initialize Remote Config
  final remoteConfig = FirebaseRemoteConfig.instance;
  await remoteConfig.setConfigSettings(RemoteConfigSettings(
    fetchTimeout: const Duration(minutes: 1),
    minimumFetchInterval: Duration.zero,
  ));
  await remoteConfig.setDefaults(const {"is_parking_full": false});
  await remoteConfig.fetchAndActivate();

  runApp(const Park2FlyApp());
}

class Park2FlyApp extends StatefulWidget {
  const Park2FlyApp({super.key});

  @override
  State<Park2FlyApp> createState() => _Park2FlyAppState();
}

class _Park2FlyAppState extends State<Park2FlyApp> {
  final ValueNotifier<ThemeMode> _themeNotifier = ValueNotifier(ThemeMode.light);

  @override
  void initState() {
    super.initState();
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final isDark = prefs.getBool('isDarkMode') ?? false;
    _themeNotifier.value = isDark ? ThemeMode.dark : ThemeMode.light;
  }

  @override
  void dispose() {
    _themeNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const Color customErrorColor = Colors.red;
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: _themeNotifier,
      builder: (_, mode, child) {
        return MaterialApp(
          title: 'Park2Fly',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF2964ae),
              error: customErrorColor,
            ),
            useMaterial3: true,
          ),
          darkTheme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF2964ae),
              brightness: Brightness.dark,
              error: customErrorColor,
            ),
            useMaterial3: true,
          ),
          themeMode: mode,
          home: BookingFormScreen(themeNotifier: _themeNotifier),
        );
      },
    );
  }
}

class BookingFormScreen extends StatefulWidget {
  final ValueNotifier<ThemeMode> themeNotifier;
  const BookingFormScreen({super.key, required this.themeNotifier});

  @override
  State<BookingFormScreen> createState() => _BookingFormScreenState();
}

class _BookingFormScreenState extends State<BookingFormScreen> with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final Color _logoBlue = const Color(0xFF2964ae);
  String _lang = 'EN';
  bool _hasAttemptedSubmit = false;
  SharedPreferences? _prefs;
  bool _isParkingFull = false;

  final TextEditingController _firstNameController = TextEditingController();
  final TextEditingController _surnameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _plateController = TextEditingController();
  final TextEditingController _commentController = TextEditingController();
  final TextEditingController _returnFlightController = TextEditingController();
  Timer? _debounce, _refreshTimer;
  StreamSubscription? _remoteConfigSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadData();
    _checkParkingStatus();
    _setupRemoteConfigListener();
    
    // Check every 5 seconds so it feels "Live"
    _refreshTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      _checkParkingStatus(forceFetch: true);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // When the user comes back to the app (Resumed), check the status immediately
    if (state == AppLifecycleState.resumed) {
      _checkParkingStatus(forceFetch: true);
    }
  }

  void _setupRemoteConfigListener() {
    debugPrint('Firebase: Real-time listener started...');
    _remoteConfigSubscription = FirebaseRemoteConfig.instance.onConfigUpdated.listen((event) async {
      debugPrint('Firebase: Config update detected!');
      await FirebaseRemoteConfig.instance.activate();
      _checkParkingStatus();
    }, onError: (error) {
      debugPrint('Firebase: Remote Config Listener Error: $error');
    });
  }

  void _checkParkingStatus({bool forceFetch = false}) async {
    if (forceFetch) {
      try {
        await FirebaseRemoteConfig.instance.fetchAndActivate();
      } catch (e) {
        debugPrint('Firebase: Manual fetch failed: $e');
      }
    }
    setState(() {
      _isParkingFull = FirebaseRemoteConfig.instance.getBool('is_parking_full');
    });
  }

  Future<void> _loadData() async {
    _prefs = await SharedPreferences.getInstance();
    setState(() {
      _firstNameController.text = _prefs!.getString('firstName') ?? '';
      _surnameController.text = _prefs!.getString('surname') ?? '';
      _emailController.text = _prefs!.getString('email') ?? '';
      _phoneController.text = _prefs!.getString('phone') ?? '';
      _plateController.text = _prefs!.getString('plate') ?? '';
      _lang = _prefs!.getString('language') ?? 'EN';
    });
  }

  Future<void> _saveData() async {
    if (_prefs == null) return;
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () async {
      await _prefs!.setString('firstName', _firstNameController.text);
      await _prefs!.setString('surname', _surnameController.text);
      await _prefs!.setString('email', _emailController.text);
      await _prefs!.setString('phone', _phoneController.text);
      await _prefs!.setString('plate', _plateController.text);
      await _prefs!.setString('language', _lang);
    });
  }

  final Map<String, Map<String, String>> _i18n = {
    'EN': {'title': 'Book Your Parking Spot', 'fn': 'First Name', 'sn': 'Surname', 'email': 'Email Address', 'phone': 'Phone Number', 'plate': 'License Plate', 'people': 'People', 'type': 'Parking Type', 'uncovered': 'Uncovered', 'covered': 'Covered', 'coveredPlus': 'Covered Plus', 'flight': 'Flight Number', 'arr': 'Arrival to Park2Fly', 'selDate': 'Select Date', 'selTime': 'Select Time', 'ret': 'Return Flight Details', 'noRet': "I don't have return details yet", 'confirm': 'Confirm Booking', 'loc': 'Location', 'web': 'Website', 'call': 'Call Us', 'comment': 'Comments/Notes/Membership Card Number', 'req': 'Required', 'consentTitle': 'Consent Required', 'consentMsg': 'I consent to the Park2Fly Application collecting and storing the above information in order to process my booking.', 'cancel': 'Cancel', 'btnConfirm': 'Confirm', 'recTitle': 'Booking Request Sent', 'recMsg': 'Your booking request has been sent. Once it has been reviewed, our team will contact you via email to confirm your reservation.', 'ok': 'OK', 'phoneLen': 'Invalid', 'emailTypo': 'Check email spelling', 'parkingFull': 'Parking is currently full. Please contact us directly for availability.'},
    'GR': {'title': 'Κλείστε τη θέση σας', 'fn': 'Όνομα', 'sn': 'Επώνυμο', 'email': 'Email', 'phone': 'Τηλέφωνο', 'plate': 'Αριθμός Πινακίδας', 'people': 'Άτομα', 'type': 'Τύπος Στάθμευσης', 'uncovered': 'Ακάλυπτο', 'covered': 'Καλυμμένο', 'coveredPlus': 'Καλυμμένο Plus', 'flight': 'Αριθμός Πτήσης', 'arr': 'Άφιξη στο Park2Fly', 'selDate': 'Επιλογή Ημερομηνίας', 'selTime': 'Επιλογή Ώρας', 'ret': 'Πληροφορίες Επιστροφής', 'noRet': 'Δεν έχω ακόμη λεπτομέρειες', 'confirm': 'Επιβεβαίωση', 'loc': 'Τοποθεσία', 'web': 'Ιστοσελίδα', 'call': 'Καλέστε μας', 'comment': 'Σχόλια/Σημειώσεις/Αριθμός Κάρτας Μέλους', 'req': 'Απαιτείται', 'consentTitle': 'Απαιτείται Συγκατάθεση', 'consentMsg': 'Συναινώ στη συλλογή και αποθήκευση των παραπάνω πληροφοριών από την εφαρμογή Park2Fly για την επεξεργασία της κράτησής μου.', 'cancel': 'Ακύρωση', 'btnConfirm': 'Επιβεβαίωση', 'recTitle': 'Το αίτημα κράτησης στάλθηκε', 'recMsg': 'Το αίτημα κράτησή σας στάλθηκε. Μόλις ελεγχθεί, η ομάδα μας θα επικοινωνήσει μαζί σας μέσω email για να επιβεβαιώσει την κράτησή σας.', 'ok': 'Εντάξει', 'phoneLen': 'Μη έγκυρο', 'emailTypo': 'Ελέγξτε την ορθογραφία', 'parkingFull': 'Ο χώρος στάθμευσης είναι γεμάτος. Επικοινωνήστε μαζί μας για διαθεσιμότητα.'},
    'RU': {'title': 'Забронировать место', 'fn': 'Имя', 'sn': 'Фамилия', 'email': 'Эл. почта', 'phone': 'Телефон', 'plate': 'Номерной знак', 'people': 'Люди', 'type': 'Тиπ парковки', 'uncovered': 'Открытая', 'covered': 'Крытая', 'coveredPlus': 'Крытая Плюс', 'flight': 'Номер рейса', 'arr': 'Прибытие в Park2Fly', 'selDate': 'Дата', 'selTime': 'Время', 'ret': 'Детали возврата', 'noRet': 'Нет данных о возврате', 'confirm': 'Подтвердить', 'loc': 'Место', 'web': 'Сайт', 'call': 'Звонок', 'comment': 'Комментарии/Номер членской карты', 'req': 'Обязательно', 'consentTitle': 'Требуется согласие', 'consentMsg': 'Я даю согласие приложению Park2Fly на сбор и хранение вышеуказанной информации для обработки моего бронирования.', 'cancel': 'Отмена', 'btnConfirm': 'Подтвердить', 'recTitle': 'Запрос на бронирование отправлен', 'recMsg': 'Ваш запрос на бронирование был отправлен. После его проверки наша команда свяжется с вами по электронной почте для подтверждения бронирования.', 'ok': 'ОК', 'phoneLen': 'Неверно', 'emailTypo': 'Проверьте написание', 'parkingFull': 'Парковка заполнена. Пожалуйста, свяжитесь с нами для уточнения наличия мест.'},
  };

  String _t(String key) => _i18n[_lang]![key]!;

  String? _parkingType;
  int? _numPeople;
  DateTime? _dropOffDate, _pickUpDate;
  TimeOfDay? _arrivalTime, _returnTime;
  bool _noReturnFlightYet = false;

  String? _validate(String? value) => (_hasAttemptedSubmit && (value == null || value.isEmpty)) ? _t('req') : null;
  String? _validateDate(Object? value) => (_hasAttemptedSubmit && value == null) ? _t('req') : null;

  void _showCupertinoTimePicker(BuildContext context, bool isArrival, FormFieldState<TimeOfDay> state) {
    TimeOfDay initialTime = isArrival ? (_arrivalTime ?? TimeOfDay.now()) : (_returnTime ?? TimeOfDay.now());
    showModalBottomSheet(
      context: context,
      builder: (BuildContext builder) => Container(
        height: 350,
        color: Theme.of(context).brightness == Brightness.dark ? Colors.grey[900] : Colors.white,
        child: Column(
          children: [
            SizedBox(
              height: 250,
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.time,
                initialDateTime: DateTime(2026, 1, 1, initialTime.hour, initialTime.minute),
                onDateTimeChanged: (DateTime newDateTime) {
                  final newTime = TimeOfDay(hour: newDateTime.hour, minute: newDateTime.minute);
                  if (isArrival) {
                    _arrivalTime = newTime;
                  } else {
                    _returnTime = newTime;
                  }
                  state.didChange(newTime);
                },
              ),
            ),
            TextButton(
              child: const Text('Done', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 30)),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openMaps() async => await launchUrl(Uri.parse('https://maps.app.goo.gl/iEXnJ5ExtazUoDHp6'), mode: LaunchMode.externalApplication);
  Future<void> _openWebsite() async => await launchUrl(Uri.parse('https://park2fly.com.cy'), mode: LaunchMode.externalApplication);
  Future<void> _makeCall() async => await launchUrl(Uri.parse('tel:+35724427999'));
  Future<void> _openInstagram() async => await launchUrl(Uri.parse('https://www.instagram.com/park2fly_larnaca/'), mode: LaunchMode.externalApplication);
  Future<void> _openFacebook() async => await launchUrl(Uri.parse('https://www.facebook.com/PARK2FLY.LARNACA/'), mode: LaunchMode.externalApplication);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _refreshTimer?.cancel();
    _remoteConfigSubscription?.cancel();
    _firstNameController.dispose();
    _surnameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _plateController.dispose();
    _commentController.dispose();
    _returnFlightController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color errorColor = Theme.of(context).colorScheme.error;
    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.only(left: 12.0, right: 12.0, top: 6.0, bottom: 0.0),
                child: Form(
                  key: _formKey,
                  autovalidateMode: _hasAttemptedSubmit ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
                  child: Column(
                    children: [
                      const SizedBox(height: 10),
                      if (_isParkingFull)
                        Container(
                          padding: const EdgeInsets.all(12),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: Colors.red.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.red),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.warning_amber_rounded, color: Colors.red),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  _t('parkingFull'),
                                  style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ),
                        ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              IconButton(
                                icon: Icon(Theme.of(context).brightness == Brightness.dark ? Icons.light_mode : Icons.dark_mode),
                                onPressed: () async {
                                  final isDark = Theme.of(context).brightness == Brightness.light;
                                  widget.themeNotifier.value = isDark ? ThemeMode.dark : ThemeMode.light;
                                  final prefs = await SharedPreferences.getInstance();
                                  await prefs.setBool('isDarkMode', isDark);
                                },
                              ),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 38.0),
                                  child: Image.asset('assets/Logo.png', height: 70, fit: BoxFit.contain, errorBuilder: (c, e, s) => const Icon(Icons.local_airport, size: 40, color: Color(0xFF2964ae))),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2.0),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(child: Text(_t('title'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: _logoBlue))),
                                DropdownButton<String>(
                                  value: _lang,
                                  onChanged: (v) {
                                    setState(() {
                                      _lang = v!;
                                      _saveData();
                                      if (_hasAttemptedSubmit) {
                                        _formKey.currentState!.validate();
                                      }
                                    });
                                  },
                                  underline: const SizedBox(),
                                  items: ['EN', 'GR', 'RU'].map((l) {
                                    return DropdownMenuItem(
                                      value: l,
                                      child: Row(
                                        children: [
                                          Image.asset('assets/${l.toLowerCase()}.png', width: 24, height: 16),
                                          const SizedBox(width: 8),
                                          Text(l, style: const TextStyle(fontSize: 16)),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ),
                          ),
                          Row(children: [
                            Expanded(child: TextFormField(controller: _firstNameController, onChanged: (v) => _saveData(), decoration: InputDecoration(labelText: _t('fn'), prefixIcon: const Icon(Icons.person, size: 16), border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8)), validator: _validate)),
                            const SizedBox(width: 8),
                            Expanded(child: TextFormField(controller: _surnameController, onChanged: (v) => _saveData(), decoration: InputDecoration(labelText: _t('sn'), prefixIcon: const Icon(Icons.person_outline, size: 16), border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8)), validator: _validate)),
                          ]),
                          const SizedBox(height: 8),
                          TextFormField(
                              controller: _emailController,
                              onChanged: (v) => _saveData(),
                              inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
                              decoration: InputDecoration(
                                  labelText: _t('email'),
                                  prefixIcon: const Icon(Icons.email, size: 16),
                                  border: const OutlineInputBorder(),
                                  contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8)
                              ),
                              keyboardType: TextInputType.emailAddress,
                              validator: (v) {
                                if (_hasAttemptedSubmit && (v == null || v.isEmpty)) return _t('req');
                                if (v != null && v.isNotEmpty) {
                                  final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[a-zA-Z]{2,}$');
                                  if (!emailRegex.hasMatch(v)) return _t('emailTypo');

                                  final lower = v.toLowerCase();
                                  final typos = [
                                    'gnail.com', 'gmaol.com', 'gmaul.com', 'gkakl.com', 'glail.com',
                                    'fmail.com', 'gbail.com', 'gmail.con', 'gmail.co', 'gmail.cmo',
                                    'gamil.com', 'gmalj.com', 'gmalil.com', 'mgail.com', 'gmal.com',
                                    'gmil.com', 'gmai.com', 'gmmail.com', 'gmaill.com', 'gmaail.com',
                                    'wgmail.com', 'gmai1.com', 'gmail.c0m', 'grmail.com', 'gmail.net',
                                    'hotnail.com', 'hotmaol.com', 'hotmaul.com', 'hotmakl.com', 'hotlail.com',
                                    'gotmail.com', 'jotmail.com', 'notmail.com', 'botmail.com', 'hotmial.com',
                                    'hotamil.com', 'hotmal.com', 'hotmil.com', 'hotmai.com', 'hotmmail.com',
                                    'hotmaill.com', 'hotmaail.com', 'whotmail.com', 'hotmai1.com', 'hotmra-il.com',
                                    'hotrnail.com', 'hotmail.con', 'hotmail.co', 'hotmail.cmo', 'homail.com',
                                    'hotmal.com', 'htmail.com',
                                    'outlock.com', 'outlool.com', 'outloik.com', 'iutlook.com', 'putlook.com',
                                    '0utlook.com', 'pitlook.com', 'oytlook.com', 'oulook.com', 'otlook.com',
                                    'outlok.com', 'outloook.com', 'outlllook.com', 'woutlook.com', 'out1ook.com',
                                    'outl00k.com', 'outlo0k.com', 'outl0ok.com', 'outlook.con', 'outlook.co',
                                    'outlook.cmo', 'outlok.com',
                                    'yaho.com', 'yahor.com', 'yahi.com', 'yahou.com', 'yaho0.com',
                                    'yaho9.com', 'yah0o.com', 'yah00.com', 'yshoo.com', 'uahoo.com',
                                    'tahoo.com', 'gahoo.com', 'hahoo.com', 'ayhoo.com', 'yahwo.com',
                                    'yahm.com', 'yahmo.com', 'wyahoo.com', 'yahoo.con', 'yahoo.co',
                                    'yahoo.cmo',
                                    'iclud.com', 'icloud.co'
                                  ];
                                  if (typos.any((t) => lower.endsWith(t))) {
                                    if (lower.endsWith('gmail.co') && !lower.endsWith('gmail.com')) return _t('emailTypo');
                                    return _t('emailTypo');
                                  }
                                }
                                return null;
                              }
                          ),
                          const SizedBox(height: 8),
                          Row(children: [
                            Expanded(
                                flex: _lang == 'GR' ? 45 : 50,
                                child: TextFormField(
                                controller: _phoneController,
                                onChanged: (v) => _saveData(),
                                inputFormatters: [
                                  TextInputFormatter.withFunction((oldValue, newValue) {
                                    String text = newValue.text;
                                    if (text.isEmpty) return newValue;
                                    if (newValue.text.length < oldValue.text.length) return newValue;
                                    final String digits = text.replaceAll(RegExp(r'\D'), '');
                                    String formatted = text;
                                    if (text.startsWith('+44')) {
                                      String d = digits;
                                      if (d.startsWith('44')) d = d.substring(2);
                                      formatted = '+44';
                                      if (d.isNotEmpty) formatted += ' ${d.substring(0, d.length > 2 ? 2 : d.length)}';
                                      if (d.length > 2) formatted += ' ${d.substring(2, d.length > 6 ? 6 : d.length)}';
                                      if (d.length > 6) formatted += ' ${d.substring(6, d.length > 10 ? 10 : d.length)}';
                                    } else if (text.startsWith('+7')) {
                                      String d = digits;
                                      if (d.startsWith('7')) d = d.substring(1);
                                      formatted = '+7';
                                      if (d.isNotEmpty) formatted += ' ${d.substring(0, d.length > 3 ? 3 : d.length)}';
                                      if (d.length > 3) formatted += ' ${d.substring(3, d.length > 6 ? 6 : d.length)}';
                                      if (d.length > 6) formatted += ' ${d.substring(6, d.length > 10 ? 10 : d.length)}';
                                    } else if (digits.length <= 8) {
                                      if (digits.length > 2) {
                                        formatted = '${digits.substring(0, 2)} ${digits.substring(2)}';
                                      } else {
                                        formatted = digits;
                                      }
                                    }
                                    return TextEditingValue(text: formatted, selection: TextSelection.collapsed(offset: formatted.length));
                                  }),
                                ],
                                decoration: InputDecoration(labelText: _t('phone'), prefixIcon: const Icon(Icons.phone, size: 16), border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8)),
                                keyboardType: TextInputType.phone,
                                validator: (v) {
                                  if (_hasAttemptedSubmit && (v == null || v.isEmpty)) return _t('req');
                                  if (v != null && v.isNotEmpty) {
                                    final cleaned = v.replaceAll(RegExp(r'[\s\-\+\(\)]'), '');
                                    if (cleaned.length < 8 || !RegExp(r'^[0-9]+$').hasMatch(cleaned)) {
                                      return _t('phoneLen');
                                    }
                                    if (cleaned.length == 8) {
                                      final prefix = cleaned.substring(0, 2);
                                      final validPrefixes = ['99', '97', '96', '95', '94', '22', '23', '24', '25', '26', '70', '77', '80'];
                                      if (!validPrefixes.contains(prefix)) {
                                        return _t('phoneLen');
                                      }
                                    } else if (cleaned.length > 8) {
                                      final isCy = cleaned.startsWith('357') && cleaned.length == 11;
                                      final isUk = cleaned.startsWith('44') && cleaned.length == 12;
                                      final isRu = cleaned.startsWith('7') && cleaned.length == 11;
                                      if (!isCy && !isUk && !isRu) {
                                        return _t('phoneLen');
                                      }
                                    }
                                  }
                                  return null;
                                }
                            )),
                            const SizedBox(width: 8),
                            Expanded(
                                flex: _lang == 'GR' ? 55 : 50,
                                child: TextFormField(controller: _plateController, onChanged: (v) => _saveData(), decoration: InputDecoration(labelText: _t('plate'), prefixIcon: const Icon(Icons.directions_car, size: 16), border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8)), validator: _validate)),
                          ]),
                          const SizedBox(height: 8),
                          Row(children: [
                            Expanded(
                              flex: _lang == 'GR' ? 58 : 50,
                              child: FormField<String>(
                                initialValue: _parkingType,
                                validator: _validate,
                                builder: (state) => Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    DropdownMenu<String>(
                                      initialSelection: _parkingType,
                                      expandedInsets: EdgeInsets.zero,
                                      menuHeight: 300,
                                      label: Text(_t('type'), style: TextStyle(color: state.hasError ? errorColor : null)),
                                      leadingIcon: const Icon(Icons.local_parking, size: 16),
                                      requestFocusOnTap: false,
                                      onSelected: (v) {
                                        setState(() => _parkingType = v);
                                        state.didChange(v);
                                      },
                                      dropdownMenuEntries: [
                                        DropdownMenuEntry(value: 'Uncovered', label: _t('uncovered'), style: MenuItemButton.styleFrom(alignment: Alignment.center), labelWidget: Column(mainAxisSize: MainAxisSize.min, children: [const SizedBox(height: 14), Text(_t('uncovered'), style: const TextStyle(fontSize: 16), textAlign: TextAlign.center), const SizedBox(height: 15), const Divider(height: 1, thickness: 0.5, indent: 20, endIndent: 20)])),
                                        DropdownMenuEntry(value: 'Covered', label: _t('covered'), style: MenuItemButton.styleFrom(alignment: Alignment.center), labelWidget: Column(mainAxisSize: MainAxisSize.min, children: [const SizedBox(height: 14), Text(_t('covered'), style: const TextStyle(fontSize: 16), textAlign: TextAlign.center), const SizedBox(height: 15), const Divider(height: 1, thickness: 0.5, indent: 20, endIndent: 20)])),
                                        DropdownMenuEntry(value: 'Covered Plus', label: _t('coveredPlus'), style: MenuItemButton.styleFrom(alignment: Alignment.center), labelWidget: Column(mainAxisSize: MainAxisSize.min, children: [const SizedBox(height: 20), Text(_t('coveredPlus'), style: const TextStyle(fontSize: 16), textAlign: TextAlign.center), const SizedBox(height: 15), const Divider(height: 1, color: Colors.transparent)])),
                                      ],
                                      inputDecorationTheme: InputDecorationTheme(
                                        border: OutlineInputBorder(borderSide: BorderSide(color: state.hasError ? errorColor : Colors.grey)),
                                        enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: state.hasError ? errorColor : Colors.grey)),
                                        focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: state.hasError ? errorColor : _logoBlue)),
                                        labelStyle: TextStyle(color: state.hasError ? errorColor : null),
                                        floatingLabelStyle: TextStyle(color: state.hasError ? errorColor : null),
                                        contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                                      ),
                                    ),
                                    if (state.hasError)
                                      Padding(
                                        padding: const EdgeInsets.only(left: 12, top: 4),
                                        child: Text(state.errorText!, style: TextStyle(color: errorColor, fontSize: 12)),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: _lang == 'GR' ? 42 : 50,
                              child: FormField<int>(
                                initialValue: _numPeople,
                                validator: _validateDate,
                                builder: (state) => Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    DropdownMenu<int>(
                                      initialSelection: state.value,
                                      expandedInsets: EdgeInsets.zero,
                                      menuHeight: 300,
                                      label: Text(_t('people'), style: TextStyle(color: state.hasError ? errorColor : null)),
                                      leadingIcon: const Icon(Icons.people, size: 16),
                                      requestFocusOnTap: false,
                                      onSelected: (v) {
                                        setState(() => _numPeople = v);
                                        state.didChange(v);
                                      },
                                      dropdownMenuEntries: List.generate(20, (index) => index + 1)
                                          .map((val) => DropdownMenuEntry(
                                          value: val,
                                          label: val.toString(),
                                          style: MenuItemButton.styleFrom(alignment: Alignment.center),
                                          labelWidget: val == 20
                                              ? Column(mainAxisSize: MainAxisSize.min, children: [const SizedBox(height: 14), Text(val.toString(), style: const TextStyle(fontSize: 16), textAlign: TextAlign.center), const SizedBox(height: 15), const SizedBox(height: 1)])
                                              : Column(mainAxisSize: MainAxisSize.min, children: [const SizedBox(height: 14), Text(val.toString(), style: const TextStyle(fontSize: 16), textAlign: TextAlign.center), const SizedBox(height: 15), const Divider(height: 1, thickness: 0.5, indent: 20, endIndent: 20)])))
                                          .toList(),
                                      inputDecorationTheme: InputDecorationTheme(
                                        border: OutlineInputBorder(borderSide: BorderSide(color: state.hasError ? errorColor : Colors.grey)),
                                        enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: state.hasError ? errorColor : Colors.grey)),
                                        focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: state.hasError ? errorColor : _logoBlue)),
                                        labelStyle: TextStyle(color: state.hasError ? errorColor : null),
                                        floatingLabelStyle: TextStyle(color: state.hasError ? errorColor : null),
                                        contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                                      ),
                                    ),
                                    if (state.hasError)
                                      Padding(
                                        padding: const EdgeInsets.only(left: 12, top: 4),
                                        child: Text(state.errorText!, style: TextStyle(color: errorColor, fontSize: 12)),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ]),
                          const SizedBox(height: 10),
                          Text(_t('arr'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: _logoBlue)),
                          const SizedBox(height: 5),
                          Row(children: [
                            Expanded(
                              child: FormField<DateTime>(
                                validator: _validateDate,
                                builder: (state) => Column(
                                  children: [
                                    SizedBox(
                                      width: double.infinity,
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(side: BorderSide(color: state.hasError ? errorColor : Colors.grey, width: 1.0), foregroundColor: state.hasError ? errorColor : null, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4))),
                                        icon: const Icon(Icons.calendar_month, size: 14),
                                        label: Text(state.value == null ? _t('selDate') : '${state.value!.day}/${state.value!.month}/${state.value!.year}', style: const TextStyle(fontSize: 12)),
                                        onPressed: () async {
                                          DateTime? p = await showDatePicker(context: context, initialDate: DateTime.now(), firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365)));
                                          if (p != null) {
                                            setState(() => _dropOffDate = p);
                                            state.didChange(p);
                                          }
                                        },
                                      ),
                                    ),
                                    Visibility(visible: state.hasError, child: Padding(padding: const EdgeInsets.only(left: 12.0), child: Align(alignment: Alignment.centerLeft, child: Text(state.errorText ?? '', style: TextStyle(color: errorColor, fontSize: 12))))),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FormField<TimeOfDay>(
                                validator: _validateDate,
                                builder: (state) => Column(
                                  children: [
                                    SizedBox(
                                      width: double.infinity,
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(side: BorderSide(color: state.hasError ? errorColor : Colors.grey, width: 1.0), foregroundColor: state.hasError ? errorColor : null, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4))),
                                        icon: const Icon(Icons.access_time, size: 14),
                                        label: Text(state.value == null ? _t('selTime') : state.value!.format(context), style: const TextStyle(fontSize: 12)),
                                        onPressed: () => _showCupertinoTimePicker(context, true, state),
                                      ),
                                    ),
                                    Visibility(visible: state.hasError, child: Padding(padding: const EdgeInsets.only(left: 12.0), child: Align(alignment: Alignment.centerLeft, child: Text(state.errorText ?? '', style: TextStyle(color: errorColor, fontSize: 12))))),
                                  ],
                                ),
                              ),
                            ),
                          ]),
                          const SizedBox(height: 10),
                          Text(_t('ret'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: _logoBlue)),
                          Transform.translate(
                            offset: const Offset(0, -10),
                            child: Row(children: [
                              Checkbox(value: _noReturnFlightYet, onChanged: (v) => setState(() => _noReturnFlightYet = v!)),
                              Expanded(child: Text(_t('noRet'), style: const TextStyle(fontSize: 16)))
                            ]),
                          ),
                          if (!_noReturnFlightYet)
                            Transform.translate(
                              offset: const Offset(0, -10),
                              child: Column(
                                children: [
                                  TextFormField(controller: _returnFlightController, decoration: InputDecoration(labelText: _t('flight'), prefixIcon: const Icon(Icons.flight_land, size: 16), border: const OutlineInputBorder(), contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8)), validator: _validate),
                                  const SizedBox(height: 8),
                                  Row(children: [
                                    Expanded(
                                      child: FormField<DateTime>(
                                        validator: _validateDate,
                                        builder: (state) => Column(
                                          children: [
                                            SizedBox(
                                              width: double.infinity,
                                              child: OutlinedButton.icon(
                                                style: OutlinedButton.styleFrom(side: BorderSide(color: state.hasError ? errorColor : Colors.grey, width: 1.0), foregroundColor: state.hasError ? errorColor : null, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4))),
                                                icon: const Icon(Icons.calendar_month, size: 14),
                                                label: Text(state.value == null ? _t('selDate') : '${state.value!.day}/${state.value!.month}/${state.value!.year}', style: const TextStyle(fontSize: 12)),
                                                onPressed: () async {
                                                  DateTime? p = await showDatePicker(context: context, initialDate: _dropOffDate ?? DateTime.now(), firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365)));
                                                  if (p != null) {
                                                    setState(() => _pickUpDate = p);
                                                    state.didChange(p);
                                                  }
                                                },
                                              ),
                                            ),
                                            Visibility(visible: state.hasError, child: Padding(padding: const EdgeInsets.only(left: 12.0), child: Align(alignment: Alignment.centerLeft, child: Text(state.errorText ?? '', style: TextStyle(color: errorColor, fontSize: 12))))),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: FormField<TimeOfDay>(
                                        validator: _validateDate,
                                        builder: (state) => Column(
                                          children: [
                                            SizedBox(
                                              width: double.infinity,
                                              child: OutlinedButton.icon(
                                                style: OutlinedButton.styleFrom(side: BorderSide(color: state.hasError ? errorColor : Colors.grey, width: 1.0), foregroundColor: state.hasError ? errorColor : null, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4))),
                                                icon: const Icon(Icons.access_time, size: 14),
                                                label: Text(state.value == null ? _t('selTime') : state.value!.format(context), style: const TextStyle(fontSize: 12)),
                                                onPressed: () => _showCupertinoTimePicker(context, false, state),
                                              ),
                                            ),
                                            Visibility(visible: state.hasError, child: Padding(padding: const EdgeInsets.only(left: 12.0), child: Align(alignment: Alignment.centerLeft, child: Text(state.errorText ?? '', style: TextStyle(color: errorColor, fontSize: 12))))),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ]),
                                ],
                              ),
                            ),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: _commentController,
                            maxLines: 2,
                            textInputAction: TextInputAction.done,
                            decoration: InputDecoration(
                              labelText: _t('comment'),
                              prefixIcon: const Icon(Icons.comment, size: 16),
                              border: const OutlineInputBorder(),
                              contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      const SizedBox(height: 10),
                      Column(
                        children: [
                          SizedBox(
                            height: 50,
                            width: double.infinity,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _logoBlue,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              onPressed: _isParkingFull ? null : () {
                                setState(() => _hasAttemptedSubmit = true);
                                if (_formKey.currentState!.validate()) {
                                  showDialog(
                                    context: context,
                                    builder: (context) => AlertDialog(
                                      title: Center(child: Text(_t('consentTitle'))),
                                      content: Text(_t('consentMsg')),
                                      actions: [
                                        TextButton(
                                          onPressed: () => Navigator.pop(context),
                                          child: Text(_t('cancel')),
                                        ),
                                        ElevatedButton(
                                          onPressed: () async {
                                            Navigator.pop(context); // Close consent dialog

                                            // Show loading indicator
                                            showDialog(
                                              context: this.context,
                                              barrierDismissible: false,
                                              builder: (context) => const Center(child: CircularProgressIndicator()),
                                            );

                                            // Prepare the data for EmailJS
                                            final String arrTimeStr = (_arrivalTime != null) ? '${_arrivalTime!.hour.toString().padLeft(2, '0')}:${_arrivalTime!.minute.toString().padLeft(2, '0')}' : '';
                                            final String retTimeStr = (_returnTime != null) ? '${_returnTime!.hour.toString().padLeft(2, '0')}:${_returnTime!.minute.toString().padLeft(2, '0')}' : '';
                                            final Map<String, dynamic> templateParams = {
                                              'firstName': _firstNameController.text.trim(),
                                              'lastName': _surnameController.text.trim(),
                                              'email': _emailController.text.trim(),
                                              'phoneNumber': _phoneController.text.trim(),
                                              'carLicensePlate': _plateController.text.trim(),
                                              'parkingType': _parkingType == '1_uncovered' ? 'Uncovered' : (_parkingType == '2_covered' ? 'Covered' : (_parkingType == '3_covered_plus' ? 'Covered Plus' : 'Not Selected')),
                                              'numPeople': _numPeople?.toString() ?? '1',
                                              'arrivalDateTime': _dropOffDate != null && _arrivalTime != null
                                                  ? '${_dropOffDate!.day}/${_dropOffDate!.month}/${_dropOffDate!.year} at $arrTimeStr'
                                                  : 'Not provided',
                                              'returnFlightNumber': _returnFlightController.text.trim(),
                                              'returnFlightDateTime': !_noReturnFlightYet && _pickUpDate != null && _returnTime != null
                                                  ? '${_pickUpDate!.day}/${_pickUpDate!.month}/${_pickUpDate!.year} at $retTimeStr'
                                                  : 'N/A',
                                              'noReturnDetailsYet': _noReturnFlightYet ? 'Yes' : 'No',
                                              'comments': _commentController.text.trim(),
                                            };
                                            try {
                                              final url = Uri.parse('https://api.emailjs.com/api/v1.0/email/send');
                                              final response = await http.post(
                                                url,
                                                headers: {'Content-Type': 'application/json'},
                                                body: json.encode({
                                                  'service_id': 'service_ec0je79',
                                                  'template_id': 'template_4ooxugw',
                                                  'user_id': 'L8-_KiIXs0Xn3xlkr',
                                                  'template_params': templateParams,
                                                }),
                                              );
                                              debugPrint('EmailJS Success: ${response.statusCode}');

                                              if (response.statusCode != 200) {
                                                throw 'Status Code: ${response.statusCode} - ${response.body}';
                                              }

                                              if (!mounted) return;
                                              Navigator.pop(this.context); // Close loading indicator

                                              // Show Success Dialog
                                              showDialog(
                                                context: this.context,
                                                builder: (context) => AlertDialog(
                                                  title: Center(child: Text(_t('recTitle'))),
                                                  content: Text(_t('recMsg')),
                                                  actionsAlignment: MainAxisAlignment.center,
                                                  actions: [
                                                    ElevatedButton(
                                                      onPressed: () => Navigator.pop(context),
                                                      child: Text(_t('ok')),
                                                    ),
                                                  ],
                                                ),
                                              );
                                            } catch (e) {
                                              debugPrint('EmailJS Error: $e');
                                              if (!mounted) return;
                                              Navigator.pop(this.context); // Close loading indicator

                                              String errorMsg = 'Failed to send booking. Please try again.';
                                              if (e is emailjs.EmailJSResponseStatus) {
                                                errorMsg = 'EmailJS Error: ${e.status} - ${e.text}';
                                              }

                                              ScaffoldMessenger.of(this.context).showSnackBar(
                                                SnackBar(content: Text(errorMsg)),
                                              );
                                            }
                                          },
                                          child: Text(_t('btnConfirm')),
                                        ),
                                      ],
                                    ),
                                  );
                                }
                              },
                              child: Text(_t('confirm'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Divider(height: 1),
                          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                            IconButton(onPressed: _openMaps, icon: const Icon(Icons.location_on, color: Colors.red, size: 30)),
                            IconButton(onPressed: _openWebsite, icon: const Icon(Icons.language, color: Color(0xFF2964ae), size: 30)),
                            IconButton(onPressed: _makeCall, icon: const Icon(Icons.phone, color: Colors.green, size: 30)),
                            IconButton(onPressed: _openInstagram, icon: const FaIcon(FontAwesomeIcons.instagram, color: Color(0xFFE1306C), size: 30)),
                            IconButton(onPressed: _openFacebook, icon: const FaIcon(FontAwesomeIcons.facebook, color: Color(0xFF4267B2), size: 30)),
                          ]),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}