import { bookingPage } from '../../modules/booking/booking.page';
import { storefrontPage } from '../../modules/shop/storefront.page';
import { localizeBooking, localizeStorefront, PAGE_PAIRS } from './pages';

describe('pages publiques en anglais', () => {
  const shop = storefrontPage('awa-beaute');
  const booking = bookingPage('awa-beaute');

  it('chaque texte à traduire existe bien dans la page (sinon il a changé)', () => {
    const missing = (html: string, pairs: [string, string][]) =>
      pairs.filter(([fr]) => !html.includes(fr)).map(([fr]) => fr);
    expect(missing(shop, PAGE_PAIRS.storefront)).toEqual([]);
    expect(missing(booking, PAGE_PAIRS.booking)).toEqual([]);
  });

  it('anglais : textes remplacés, français inchangé par défaut', () => {
    const en = localizeStorefront(shop, 'en');
    expect(en).toContain('<html lang="en">');
    expect(en).toContain('Add to cart · ');
    expect(en).not.toContain("'Ajouter au panier · '");
    expect(localizeStorefront(shop, 'fr')).toBe(shop);
    expect(localizeBooking(booking, 'en')).toContain('Book an appointment');
  });
});
