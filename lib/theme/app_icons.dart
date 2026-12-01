import 'package:flutter/widgets.dart';
import 'package:lucide_flutter/lucide_flutter.dart';

/// One icon vocabulary for the whole app: Lucide line icons at a consistent
/// 1.75–2px optical stroke. Regular glyphs mark idle/navigation; bolder weights
/// come from thicker strokes via [emphasis] where a state needs more presence.
class AppIcons {
  AppIcons._();

  // Navigation
  static const IconData home = LucideIcons.house;
  static const IconData homeActive = LucideIcons.house;
  static const IconData trips = LucideIcons.receipt;
  static const IconData tripsActive = LucideIcons.receipt;
  static const IconData inbox = LucideIcons.inbox;
  static const IconData inboxActive = LucideIcons.inbox;
  static const IconData profile = LucideIcons.user;
  static const IconData profileActive = LucideIcons.user;
  static const IconData route = LucideIcons.route;
  static const IconData routeBold = LucideIcons.route;

  // Ride / map
  static const IconData car = LucideIcons.car;
  static const IconData carBold = LucideIcons.carFront;
  static const IconData moto = LucideIcons.bike;
  static const IconData pool = LucideIcons.users;
  static const IconData poolBold = LucideIcons.users;
  static const IconData premium = LucideIcons.star;
  static const IconData pin = LucideIcons.mapPin;
  static const IconData pickup = LucideIcons.circle;
  static const IconData locate = LucideIcons.crosshair;
  static const IconData navigation = LucideIcons.navigation;
  static const IconData walk = LucideIcons.personStanding;
  static const IconData timeline = LucideIcons.list;
  static const IconData flag = LucideIcons.flag;
  static const IconData map = LucideIcons.map;
  static const IconData vehicle = LucideIcons.carTaxiFront;

  // Actions / states
  static const IconData back = LucideIcons.chevronLeft;
  static const IconData forward = LucideIcons.chevronRight;
  static const IconData close = LucideIcons.x;
  static const IconData check = LucideIcons.check;
  static const IconData checkCircle = LucideIcons.circleCheck;
  static const IconData search = LucideIcons.search;
  static const IconData clock = LucideIcons.clock;
  static const IconData hourglass = LucideIcons.hourglass;
  static const IconData play = LucideIcons.play;
  static const IconData refresh = LucideIcons.refreshCw;
  static const IconData payment = LucideIcons.creditCard;
  static const IconData payments = LucideIcons.circleDollarSign;
  static const IconData offer = LucideIcons.tag;
  static const IconData info = LucideIcons.info;
  static const IconData swap = LucideIcons.arrowLeftRight;
  static const IconData login = LucideIcons.logOut;

  // Forms / profile
  static const IconData mail = LucideIcons.mail;
  static const IconData lock = LucideIcons.lock;
  static const IconData password = LucideIcons.key;
  static const IconData phone = LucideIcons.phone;
  static const IconData person = LucideIcons.user;
  static const IconData personAdd = LucideIcons.userPlus;
  static const IconData personRemove = LucideIcons.userMinus;
  static const IconData people = LucideIcons.users;
  static const IconData assignment = LucideIcons.clipboardList;
  static const IconData doneAll = LucideIcons.checkCheck;
}
