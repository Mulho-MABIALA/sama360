import { EN } from './en';
import { langOf, listOf, money, msg, plural, t } from './i18n';

describe('i18n serveur', () => {
  it('garde le français et traduit en anglais, valeurs comprises', () => {
    const m = msg('Caisse de {0} : il manque {1}', ['Awa', money(12500)]);
    expect(t(m, 'fr')).toBe('Caisse de Awa : il manque 12 500 F');
    expect(t(m, 'en')).toBe("Awa's register: 12,500 F missing");
  });

  it('traduit les textes imbriqués, les listes et le pluriel', () => {
    expect(t(msg('{0} introuvable', [msg('Produit')]), 'en')).toBe('Product not found');
    expect(t(msg('Motif : {0}', [listOf([msg('Espèces'), 'Wave'])]), 'en')).toBe('Reason: Cash, Wave');
    expect(t(plural(3, '{0} vente', '{0} ventes'), 'en')).toBe('3 sales');
    expect(t(plural(1, '{0} vente', '{0} ventes'), 'en')).toBe('1 sale');
  });

  it('laisse en français une phrase sans traduction', () => {
    expect(t('Phrase inconnue', 'en')).toBe('Phrase inconnue');
  });

  it('lit la langue : X-Lang, puis Accept-Language, sinon français', () => {
    expect(langOf({ 'x-lang': 'en' })).toBe('en');
    expect(langOf({ 'accept-language': 'en-US,en;q=0.9' })).toBe('en');
    expect(langOf({ 'accept-language': 'wo-SN' })).toBe('fr');
    expect(langOf({})).toBe('fr');
  });

  it('garde les mêmes {n} dans chaque traduction', () => {
    const marks = (s: string) => [...new Set(s.match(/\{\d\}/g) ?? [])].sort().join();
    const bad = Object.entries(EN).filter(([fr, en]) => marks(fr) !== marks(en));
    expect(bad).toEqual([]);
  });
});
