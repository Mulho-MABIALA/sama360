import type { Lang } from './i18n';

/**
 * Pages publiques (boutique en ligne, réservation) en anglais : la page est écrite en français,
 * chaque morceau de texte connu est remplacé dans le HTML final (les plus longs d'abord).
 * Pas d'apostrophe droite dans l'anglais : les textes sont dans des chaînes JavaScript '…'.
 */
const SHARED: [string, string][] = [
  ['<html lang="fr">', '<html lang="en">'],
  ["new Intl.NumberFormat('fr-FR')", "new Intl.NumberFormat('en-US')"],
  ["'Erreur, réessayez'", "'Something went wrong, try again'"],
  ["'Réessayer'", "'Try again'"],
  ["'Indiquez votre nom'", "'Enter your name'"],
  ["'Indiquez votre numéro de téléphone'", "'Enter your phone number'"],
  ['💬 Écrire à la boutique', '💬 Message the shop'],
  ['>Votre nom</label>', '>Your name</label>'],
  ['>Téléphone</label>', '>Phone</label>'],
];

const STOREFRONT: [string, string][] = [
  // Chargement, couverture, barre du haut
  ['Chargement de la boutique…', 'Loading the shop…'],
  ["' · boutique en ligne'", "' · online shop'"],
  ["'Boutique en ligne'", "'Online shop'"],
  ['<title>Boutique</title>', '<title>Shop</title>'],
  ['aria-label="Panier"', 'aria-label="Cart"'],
  ['aria-label="Voir les produits"', 'aria-label="See the products"'],
  ['aria-label="Trier"', 'aria-label="Sort"'],
  ['aria-label="Fermer"', 'aria-label="Close"'],
  ['aria-label="Un de moins"', 'aria-label="One less"'],
  ['aria-label="Un de plus"', 'aria-label="One more"'],
  ['aria-label="Votre commande"', 'aria-label="Your order"'],
  ['Découvrir la boutique <i>›</i>', 'Visit the shop <i>›</i>'],
  ['🟢 Ouvert maintenant', '🟢 Open now'],
  ['🌙 Fermé en ce moment', '🌙 Closed right now'],
  [
    "🛵 Livraison' + (zoned ? (from ? ' dès ' + money(from) : ' selon la zone') : (s.deliveryFee ? ' ' + money(s.deliveryFee) : ' offerte'))",
    "🛵 Delivery' + (zoned ? (from ? ' from ' + money(from) : ' by area') : (s.deliveryFee ? ' ' + money(s.deliveryFee) : ' free'))",
  ],
  ['🎁 Livraison offerte dès ', '🎁 Free delivery from '],
  ['🏬 Retrait en boutique', '🏬 Pickup in the shop'],
  ['">Minimum \' + money(s.minOrder)', '">Minimum order \' + money(s.minOrder)'],
  ['📅 Prendre rendez-vous', '📅 Book an appointment'],
  ['⏸ Commandes en pause', '⏸ Orders paused'],
  ["'Commandes en pause'", "'Orders paused'"],
  ['title="Commandes en pause"', 'title="Orders paused"'],
  [
    "'La boutique ne prend pas de commandes pour le moment. Revenez très vite !'",
    "'The shop is not taking orders right now. Come back very soon!'",
  ],
  ["'La boutique ne prend pas de commandes pour le moment.'", "'The shop is not taking orders right now.'"],
  ['<h2>Nos produits</h2>', '<h2>Our products</h2>'],
  ["n + ' produit' + (n > 1 ? 's' : '')", "n + ' product' + (n > 1 ? 's' : '')"],
  ['placeholder="Rechercher un produit"', 'placeholder="Search for a product"'],
  [
    "['', 'Pertinence'], ['asc', 'Prix croissant'], ['desc', 'Prix décroissant'], ['promo', 'Promotions'], ['az', 'De A à Z']",
    "['', 'Relevance'], ['asc', 'Price: low to high'], ['desc', 'Price: high to low'], ['promo', 'On sale'], ['az', 'A to Z']",
  ],
  ['data-cat="">Tout</button>', 'data-cat="">All</button>'],
  ['Boutique propulsée par XIM', 'Shop powered by XIM'],
  // Infos pratiques
  [
    "[['mon','Lundi'],['tue','Mardi'],['wed','Mercredi'],['thu','Jeudi'],['fri','Vendredi'],['sat','Samedi'],['sun','Dimanche']]",
    "[['mon','Monday'],['tue','Tuesday'],['wed','Wednesday'],['thu','Thursday'],['fri','Friday'],['sat','Saturday'],['sun','Sunday']]",
  ],
  ['<h3>Horaires</h3>', '<h3>Opening hours</h3>'],
  [": 'Fermé') + '</td>", ": 'Closed') + '</td>"],
  ['<h3>Infos pratiques</h3>', '<h3>Good to know</h3>'],
  ['>Paiements acceptés</div>', '>Payments accepted</div>'],
  ['💬 Nous écrire sur WhatsApp', '💬 Message us on WhatsApp'],
  ['<h3>Conditions</h3>', '<h3>Terms</h3>'],
  // Cartes produit
  ['\'<button class="add" disabled>Épuisé</button>\'', '\'<button class="add" disabled>Sold out</button>\''],
  ["q2 + ' au panier · Choisir' : 'Choisir'", "q2 + ' in cart · Choose' : 'Choose'"],
  ["'>Ajouter</button>'", "'>Add</button>'"],
  ['<span class="tag">En vedette</span>', '<span class="tag">Featured</span>'],
  ['<span class="badge">En vedette</span>', '<span class="badge">Featured</span>'],
  ['<span class="tag">★ Coup de cœur</span>', '<span class="tag">★ Favourite</span>'],
  ['<span class="hint">dès </span>', '<span class="hint">from </span>'],
  ["' dès ' + p.wholesaleMinQty", "' from ' + p.wholesaleMinQty"],
  ["' dès ' + shown.wholesaleMinQty", "' from ' + shown.wholesaleMinQty"],
  ['<div class="out">Rupture de stock</div>', '<div class="out">Out of stock</div>'],
  ['>Rupture de stock</div>', '>Out of stock</div>'],
  ['<h3>Nos coups de cœur</h3>', '<h3>Our favourites</h3>'],
  ['Aucun produit ne correspond.', 'No product matches.'],
  // Fiche produit
  ['Cette version est épuisée', 'This version is sold out'],
  ["'Choisissez ' + missing.join(' et ')", "'Choose ' + missing.join(' and ')"],
  ["'Ajouter au panier · '", "'Add to cart · '"],
  ['↗ Partager ce produit', '↗ Share this product'],
  ['Voir toute la boutique', 'See the whole shop'],
  // Panier et commande
  [
    "({ SN: 'du Sénégal', CI: 'de Côte d’Ivoire', CG: 'du Congo' })[s.country] || 'du pays'",
    "({ SN: 'Senegalese', CI: 'Ivorian', CG: 'Congolese' })[s.country] || 'local'",
  ],
  ["{ key: 'cash', label: 'Espèces' }", "{ key: 'cash', label: 'Cash' }"],
  ['<h2>Votre commande</h2>', '<h2>Your order</h2>'],
  [
    "Vos articles <small>' + n + ' article' + (n > 1 ? 's' : '')",
    "Your items <small>' + n + ' item' + (n > 1 ? 's' : '')",
  ],
  [' l’unité</div>', ' each</div>'],
  ['Comment recevoir votre commande ?', 'How do you want to get your order?'],
  ['<b>Livraison</b>', '<b>Delivery</b>'],
  ["'Selon votre zone'", "'Depends on your area'"],
  ["'Offerte') + (s.deliveryZone", "'Free') + (s.deliveryZone"],
  ['<b>Retrait</b>', '<b>Pickup</b>'],
  ["s.address || 'En boutique'", "s.address || 'In the shop'"],
  ['Vos coordonnées</div>', 'Your details</div>'],
  ['>Zone de livraison</label>', '>Delivery area</label>'],
  ['<option value="">Choisissez votre zone</option>', '<option value="">Choose your area</option>'],
  ["(z.fee ? money(z.fee) : 'offerte')", "(z.fee ? money(z.fee) : 'free')"],
  ['>Adresse de livraison</label>', '>Delivery address</label>'],
  ['placeholder="Quartier, rue, repère"', 'placeholder="Area, street, landmark"'],
  ['>Note pour la boutique (facultatif)</label>', '>Note for the shop (optional)</label>'],
  ['placeholder="Couleur, taille, heure de passage…"', 'placeholder="Colour, size, time you will come…"'],
  ['<span class="num">4</span>Paiement</div>', '<span class="num">4</span>Payment</div>'],
  [
    "'<div class=\"payhow\">Vous payez en espèces à la ' + (state.mode === 'delivery' ? 'livraison' : 'récupération') + '.</div>'",
    "'<div class=\"payhow\">You pay cash on ' + (state.mode === 'delivery' ? 'delivery' : 'pickup') + '.</div>'",
  ],
  ['Après l’envoi, payez <b>', 'After sending, pay <b>'],
  ["'</b> par ' + esc(pm.label)", "'</b> with ' + esc(pm.label)"],
  ["' au <b>' + esc(pm.number)", "' to <b>' + esc(pm.number)"],
  ['>lien de paiement</a>', '>payment link</a>'],
  [
    "' à la ' + (state.mode === 'delivery' ? 'livraison' : 'récupération')",
    "' on ' + (state.mode === 'delivery' ? 'delivery' : 'pickup')",
  ],
  ['. La boutique confirme dès réception.', '. The shop confirms as soon as it is received.'],
  ['<span>Articles</span>', '<span>Items</span>'],
  ['<span>Livraison</span>', '<span>Delivery</span>'],
  [
    "(zoned && !state.zone ? 'selon la zone' : fee ? money(fee) : 'Offerte')",
    "(zoned && !state.zone ? 'by area' : fee ? money(fee) : 'Free')",
  ],
  ['<span>Total à payer</span>', '<span>Total to pay</span>'],
  ['🎁 Plus que ', '🎁 Only '],
  [' pour la livraison offerte', ' more for free delivery'],
  [
    "Il manque ' + money(s.minOrder - sub) + ' pour atteindre le minimum de commande (' + money(s.minOrder) + ').",
    "Add ' + money(s.minOrder - sub) + ' more to reach the minimum order (' + money(s.minOrder) + ').",
  ],
  ["'>Envoyer la commande · '", "'>Send the order · '"],
  ['Continuer mes achats', 'Continue shopping'],
  [
    '🔒 Pas de compte à créer. La boutique vous confirme la commande par téléphone ou WhatsApp.',
    '🔒 No account needed. The shop confirms your order by phone or WhatsApp.',
  ],
  ["'Entrez un numéro ' + countryOf + ' (+' + dial + ')'", "'Enter a ' + countryOf + ' number (+' + dial + ')'"],
  ["'Choisissez votre zone de livraison'", "'Choose your delivery area'"],
  ["'Indiquez l’adresse de livraison'", "'Enter the delivery address'"],
  ["'Envoi…'", "'Sending…'"],
  // Suivi de commande
  ["'Bonjour, je viens de passer la commande ' + o.number + ' :", "'Hello, I have just placed order ' + o.number + ':"],
  ["'\\nTotal : '", "'\\nTotal: '"],
  ["'\\nLivraison : '", "'\\nDelivery: '"],
  ["'\\nRetrait en boutique'", "'\\nPickup in the shop'"],
  ["'\\nPaiement : '", "'\\nPayment: '"],
  ['✓ Commande <span', '✓ Order <span'],
  ["'Cette commande a été annulée.'", "'This order has been cancelled.'"],
  ["'Merci ' + esc(o.customerName) + ' ! '", "'Thank you ' + esc(o.customerName) + '! '"],
  ["'La boutique va confirmer votre commande.'", "'The shop will confirm your order.'"],
  ["'Suivez son avancement ici.'", "'Follow its progress here.'"],
  ["'🛵 Livraison : '", "'🛵 Delivery: '"],
  ['💳 Paiement : ', '💳 Payment: '],
  ['\'<div class="payhow">Payez <b>\'', '\'<div class="payhow">Pay <b>\''],
  ['>payer maintenant</a>', '>pay now</a>'],
  [', puis envoyez la capture sur WhatsApp.', ', then send the screenshot on WhatsApp.'],
  ['>Retour à la boutique</button>', '>Back to the shop</button>'],
  ['Gardez cette page : elle se met à jour toute seule.', 'Keep this page: it updates by itself.'],
  ['<h2>Boutique introuvable</h2>', '<h2>Shop not found</h2>'],
  // Étapes du suivi
  ["new: 'Reçue'", "new: 'Received'"],
  ["confirmed: 'Confirmée'", "confirmed: 'Confirmed'"],
  ["ready: 'Prête'", "ready: 'Ready'"],
  ["delivering: 'En route'", "delivering: 'On the way'"],
  [
    "completed: o.mode === 'delivery' ? 'Livrée' : 'Retirée'",
    "completed: o.mode === 'delivery' ? 'Delivered' : 'Picked up'",
  ],
];

const BOOKING: [string, string][] = [
  ["new Intl.DateTimeFormat('fr-FR'", "new Intl.DateTimeFormat('en-GB'"],
  ['<title>Prendre rendez-vous</title>', '<title>Book an appointment</title>'],
  ['<div class="empty">Chargement…</div>', '<div class="empty">Loading…</div>'],
  ["<p>Prendre rendez-vous' + (s.address", "<p>Book an appointment' + (s.address"],
  ['Aucune prestation n’est encore proposée. Contactez la boutique.', 'No service is offered yet. Contact the shop.'],
  ['<h2>1. Choisissez une prestation</h2>', '<h2>1. Choose a service</h2>'],
  ['<h2>2. Choisissez le jour</h2>', '<h2>2. Choose the day</h2>'],
  ['<h2>3. Choisissez l’heure</h2>', '<h2>3. Choose the time</h2>'],
  ['<h2>4. Vos coordonnées</h2>', '<h2>4. Your details</h2>'],
  ['Recherche des créneaux libres…', 'Looking for free slots…'],
  ['Plus de créneau libre ce jour-là. Essayez un autre jour.', 'No free slot left that day. Try another day.'],
  ['>Note (facultatif)</label>', '>Note (optional)</label>'],
  ['placeholder="Ex. mèches fournies"', 'placeholder="E.g. bringing my own hair extensions"'],
  ['id="go">Réserver \' + esc(', 'id="go">Book \' + esc('],
  ["' à ' + hourLabel(st.time) + '</button>'", "' at ' + hourLabel(st.time) + '</button>'"],
  [
    "{ weekday: 'long', day: 'numeric', month: 'long' }) + ' à ' + hourLabel(st.time);",
    "{ weekday: 'long', day: 'numeric', month: 'long' }) + ' at ' + hourLabel(st.time);",
  ],
  ['Réservation propulsée par XIM', 'Booking powered by XIM'],
  [
    "'Bonjour, je viens de réserver ' + a.serviceName + ' pour ' + when + '.'",
    "'Hello, I have just booked ' + a.serviceName + ' for ' + when + '.'",
  ],
  [' · à régler sur place</p>', ' · to pay on site</p>'],
  ['<h2>Réservation indisponible</h2>', '<h2>Booking unavailable</h2>'],
  ['>Rendez-vous réservé</h2>', '>Appointment booked</h2>'],
  ['Prendre un autre rendez-vous', 'Book another appointment'],
];

function apply(html: string, pairs: [string, string][]): string {
  let out = html;
  for (const [fr, en] of [...pairs].sort((a, b) => b[0].length - a[0].length)) out = out.split(fr).join(en);
  return out;
}

export const localizeStorefront = (html: string, lang: Lang) =>
  lang === 'en' ? apply(html, [...SHARED, ...STOREFRONT]) : html;

export const localizeBooking = (html: string, lang: Lang) =>
  lang === 'en' ? apply(html, [...SHARED, ...BOOKING]) : html;

/** Pour les tests : chaque texte français doit exister dans la page (sinon la traduction est morte). */
export const PAGE_PAIRS = { storefront: [...SHARED, ...STOREFRONT], booking: [...SHARED, ...BOOKING] };
