import { maskPhones } from './sentry';

describe('maskPhones', () => {
  it('masque les numéros de téléphone', () => {
    expect(maskPhones('Envoi impossible vers +221771234567')).toBe('Envoi impossible vers +221…67');
    expect(maskPhones('client 77 123 45 67 absent')).not.toContain('123 45');
  });
  it('laisse les petits nombres', () => {
    expect(maskPhones('Stock 1500 F, 3 articles')).toBe('Stock 1500 F, 3 articles');
  });
});
