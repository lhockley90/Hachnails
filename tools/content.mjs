// Page content for the Nails by Hach site. Words here are what Google, Gemini and ChatGPT read.

export const FAMILIES = [
  ["all", "All"],
  ["french", "French"],
  ["art", "Nail art"],
  ["glitter", "Glitter and charms"],
];

// Gallery: Rachel's own client work from @nailsbyhach_. All images are 438 x 584.
export const GALLERY = [
  { f: "long-pink-french", label: "Long square pink French", fam: "french" },
  { f: "red-christmas-french", label: "Festive red French with snowflakes", fam: "art" },
  { f: "silver-lace-butterfly", label: "Silver lace tips with butterfly charms", fam: "glitter" },
  { f: "black-french-almond", label: "Black French almond", fam: "french" },
  { f: "leopard-autumn", label: "Leopard print and chocolate almond", fam: "art" },
  { f: "mauve-rose-gold", label: "Mocha with rose-gold glitter", fam: "glitter" },
  { f: "pink-marble-french", label: "Pink marble and French almond", fam: "art" },
  { f: "classic-french-short", label: "Classic French, short square", fam: "french" },
  { f: "plum-glitter-mix", label: "Plum, pink and glitter mix", fam: "glitter" },
  { f: "red-marble-stiletto", label: "Red marble stiletto with a bow", fam: "art" },
  { f: "short-white-french", label: "Short white French", fam: "french" },
  { f: "cloud-french", label: "Soft natural French", fam: "french" },
];

export const HERO_NAILS = ["long-pink-french", "red-christmas-french", "silver-lace-butterfly", "leopard-autumn", "mauve-rose-gold"];

export const HOME_FAQ = [
  { q: "How do I book with Nails by Hach?", a: "Choose a treatment and a free time in the booking section and you're booked straight into Rachel's diary, with a confirmation by text or email. For a custom design, send your inspo pictures and Rachel will reply with a price and a time." },
  { q: "What's the difference between BIAB and acrylic?", a: "BIAB is a builder gel applied over your natural nails. It adds strength, helps nails grow and looks natural, and it soaks off gently. Acrylic is a liquid and powder system that's best for length and bold shapes like long almond, coffin or stiletto. Not sure? Add a note when you book and Rachel will advise." },
  { q: "How often will I need an infill?", a: "Most clients come back every three weeks for an infill, which rebalances the regrowth and refreshes the colour. You'll get a reminder when you're due." },
  { q: "Can I bring an inspo picture?", a: "Yes please. Add up to four photos when you book, or tap a look in the gallery to send it with your booking. Rachel will tell you if anything needs extra time." },
  { q: "I have a set on from somewhere else. Can you take it off?", a: "Yes. Tell Rachel what's on your nails now when you book so she can allow time for a gentle soak-off before your new set. Removal on its own can be booked too." },
  { q: "How does Hach Stars work?", a: "Every completed visit earns you a star. Collect six and you get a reward on your next appointment. Share your personal code with friends and you get bonus stars when they come in for the first time." },
  { q: "Can I cancel or move my appointment?", a: "Yes. Use the card link in your confirmation to cancel up to 24 hours before, then pick a new time. Inside 24 hours, message Rachel directly on Instagram." },
  { q: "Where is Nails by Hach?", a: "Nails by Hach is in Northampton. Rachel sends the address with your booking confirmation. Clients come from across the town, including Kingsthorpe, Duston, Abington, Weston Favell, Wootton and Moulton." },
];

export const PAGES = [
  {
    slug: "biab-nails-northampton",
    service: "biab-overlay",
    priceSlug: "biab-overlay",
    serviceName: "BIAB nails",
    title: "BIAB Nails in Northampton | Nails by Hach",
    desc: "BIAB nails in Northampton by Rachel at Nails by Hach. Builder gel overlays and infills that strengthen natural nails and help them grow. Book online in seconds.",
    h1: "BIAB nails in Northampton",
    lede: "Stronger, glossier natural nails that last. BIAB (builder gel) is brushed over your own nails to protect them while they grow, finished in a sheer nude, a French or any colour you like.",
    cta: "Book BIAB",
    images: ["classic-french-short", "short-white-french", "cloud-french"],
    sections: [
      ["What BIAB does", "<p>BIAB stands for builder in a bottle. It's a thicker gel that adds a strong, flexible layer to your natural nails. It stops them bending and breaking, so they can grow, and it gives a smooth, glossy finish that lasts around three weeks.</p>"],
      ["Who it suits", "<ul><li>You want your own nails longer and stronger</li><li>Your nails peel, split or bend</li><li>You're growing out acrylics or trying to stop biting</li><li>You like a natural, polished look that still lasts</li></ul>"],
      ["Overlay, infill or tips", "<p>A first BIAB appointment is an overlay on your natural nails. After that, an infill every three weeks rebalances the regrowth and refreshes the colour, so there's no need to soak everything off each time. Want more length? BIAB with tips adds it while keeping that lightweight feel.</p>"],
      ["Looking after your BIAB", "<ul><li>Use cuticle oil every day to keep nails flexible.</li><li>Wear gloves for cleaning and washing up.</li><li>Don't pick or peel it off: book a soak-off instead.</li><li>Book your infill at around three weeks.</li></ul>"],
    ],
    faq: [
      { q: "How much is BIAB in Northampton?", a: "The price guide shows current starting prices for a BIAB overlay, infill and BIAB with tips. Nail art and French are added on top." },
      { q: "How long does BIAB last?", a: "Around three weeks before an infill, depending on how fast your nails grow and how you look after them." },
      { q: "Is BIAB better for my nails than acrylic?", a: "BIAB sits on your natural nails and is soaked off gently, so it's a good choice if you want to grow and protect your own nails. Acrylic is better for extra length and bold shapes." },
      { q: "Can I have French or nail art on BIAB?", a: "Yes. French tips, chrome, glitter and hand-drawn designs can all be added. Choose them as extras when you book." },
    ],
  },
  {
    slug: "acrylic-nails-northampton",
    service: "acrylic-full-set",
    priceSlug: "acrylic-full-set",
    serviceName: "Acrylic nails",
    title: "Acrylic Nails in Northampton | Nails by Hach",
    desc: "Acrylic nails in Northampton by Rachel at Nails by Hach: full sets and infills in almond, square, coffin and stiletto, with French, chrome and nail art. Book online.",
    h1: "Acrylic nails in Northampton",
    lede: "Length, shape and a finish that lasts. Rachel builds acrylic sets in your choice of length and shape, from short squares to long almonds and stilettos, finished with gel colour, French or nail art.",
    cta: "Book an acrylic set",
    images: ["long-pink-french", "black-french-almond", "red-marble-stiletto"],
    sections: [
      ["Full set or infill", "<p>A full set adds tips and acrylic to create the length and shape you want. Every three weeks or so, an infill fills the regrowth, rebalances each nail and refreshes the colour, so your set stays strong and looks new.</p>"],
      ["Shapes and lengths", "<ul><li>Square and squoval: classic, practical and great for French</li><li>Almond: slim and elegant, flattering on every hand</li><li>Coffin: on-trend and a great canvas for art</li><li>Stiletto: bold, pointed and dramatic</li></ul>"],
      ["Make it yours", "<p>Add a French tip, chrome, glitter fade, marble or hand-drawn art, and finish with charms or gems. Tap a look in the gallery to send it with your booking, or add your own inspo pictures.</p>"],
      ["Looking after your acrylics", "<ul><li>Use cuticle oil daily to keep the skin and nail healthy.</li><li>Don't use your nails as tools for opening cans or scraping.</li><li>If a nail lifts or breaks, book a repair rather than gluing it.</li><li>Never pick acrylic off: a soak-off protects your natural nails.</li></ul>"],
    ],
    faq: [
      { q: "How much are acrylic nails in Northampton?", a: "The price guide shows starting prices for a full set and an infill. Length, French and nail art can add to the price, and you'll know before Rachel starts." },
      { q: "How long does an acrylic full set take?", a: "Allow about an hour and a half for a full set, longer for detailed art. An infill takes a little less." },
      { q: "How often do I need an acrylic infill?", a: "Most clients book an infill every three weeks to keep their set balanced and strong." },
      { q: "Can you remove acrylics from another salon?", a: "Yes. Tell Rachel when you book so she can allow time for a gentle soak-off before your new set." },
    ],
  },
  {
    slug: "gel-nails-northampton",
    service: "gel-hands",
    priceSlug: "gel-hands",
    serviceName: "Gel nails",
    title: "Gel Nails in Northampton | Gel Polish by Nails by Hach",
    desc: "Gel polish on hands and toes in Northampton by Rachel at Nails by Hach. A tidy, shape and glossy colour that lasts two to three weeks. Book online.",
    h1: "Gel nails in Northampton",
    lede: "A neat shape, tidy cuticles and a high-shine colour that won't chip for weeks. Gel polish is the quickest way to perfect nails, on your hands, your toes or both.",
    cta: "Book gel polish",
    images: ["mauve-rose-gold", "plum-glitter-mix", "cloud-french"],
    sections: [
      ["What's included", "<p>Every gel appointment includes shaping, a cuticle tidy and your choice of colour, cured under a lamp so you leave with dry, glossy nails. Add French, chrome or a glitter accent if you'd like a little extra.</p>"],
      ["Hands and toes", "<p>Gel polish on toes lasts even longer than on fingers, often four weeks or more. Book hands and toes together for holidays, weddings and nights out.</p>"],
      ["When to choose BIAB instead", "<p>Gel polish is a colour coat, not a strengthener. If your nails bend, peel or break easily, a BIAB overlay adds strength while they grow.</p>"],
    ],
    faq: [
      { q: "How long does gel polish last?", a: "Usually two to three weeks on hands and longer on toes." },
      { q: "How do I take gel polish off?", a: "Book a soak-off removal so your natural nails aren't damaged. Peeling gel off takes layers of your nail with it." },
      { q: "How much is gel polish in Northampton?", a: "See the price guide for current prices for hands and toes." },
    ],
  },
  {
    slug: "nail-art-northampton",
    service: "custom-design",
    priceSlug: "nail-art",
    serviceName: "Nail art",
    title: "Nail Art in Northampton | Custom Designs by Nails by Hach",
    desc: "Nail art in Northampton by Rachel at Nails by Hach: French, chrome, marble, animal print, seasonal designs, charms and gems. Send your inspo for a quote.",
    h1: "Nail art in Northampton",
    lede: "From a clean French to marble, animal print and festive designs with charms. Send Rachel your inspo and she'll recreate it, or help you put your own spin on it.",
    cta: "Send your inspo",
    images: ["red-christmas-french", "leopard-autumn", "silver-lace-butterfly"],
    sections: [
      ["Designs Rachel does", "<ul><li>French tips: classic white, coloured, micro and black French</li><li>Chrome, glitter fades and ombré</li><li>Marble, florals, animal print and hand-drawn details</li><li>Seasonal sets for Christmas, Halloween, Valentine's and summer</li><li>Charms, butterflies, bows and gems</li></ul>"],
      ["How pricing works", "<p>Simple extras like French or chrome are a set price on top of your treatment. Hand-drawn art is priced per nail. For a full custom set, send your inspo pictures and Rachel will reply with a price and how long to allow.</p>"],
      ["Getting the most from your inspo", "<p>Send two or three pictures you love and say what you like about each one: the colour, the shape or the design. Rachel will tell you honestly what will work on your nail length and shape.</p>"],
    ],
    faq: [
      { q: "How much does nail art cost?", a: "French, chrome and glitter are a small set price on top of your set. Hand-drawn art is priced per nail. Custom sets are quoted from your inspo pictures." },
      { q: "Can you copy a design from Instagram or Pinterest?", a: "Yes. Add the picture when you book or send a request, and Rachel will let you know the price and time needed." },
      { q: "Can I add charms to BIAB or gel?", a: "Small charms and gems can go on most sets. Larger 3D charms are best on acrylic or BIAB with tips." },
    ],
  },
];
