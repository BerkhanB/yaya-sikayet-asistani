import 'bridge360_adapter.dart';

const Bridge360PortalConfig kBesiktasBridge360Config = Bridge360PortalConfig(
  id: 'besiktas_bel',
  displayName: 'Beşiktaş Belediyesi',
  shortName: 'Beşiktaş Bel.',
  city: 'İSTANBUL',
  district: 'BEŞİKTAŞ',
  entryUrl: 'https://bridge360.besiktas.bel.tr/web-ticket.html?tscf=1',
  hostname: 'bridge360.besiktas.bel.tr',
);

class BesiktasPortalAdapter extends Bridge360PortalAdapter {
  const BesiktasPortalAdapter() : super(kBesiktasBridge360Config);
}
