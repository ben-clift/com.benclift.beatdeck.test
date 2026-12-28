/// Genres grouped into simple families, for short pick lists.
library;

/// (family, words to search for, pattern). The first pattern that matches a
/// genre name wins; the last one takes whatever is left.
const simpleFamilies = <(String, String, String)>[
  ('Drum & bass', 'drum and bass', r'drum and|jungle|liquid funk|neurofunk|jump up|techstep|darkstep|hardstep|jazzstep|funkstep|drumfunk|crossbreed|drumstep|drill and bass|sambass|halftime|darkcore'),
  ('Reggae & dub', 'reggae', r'reggae(?!ton)|dancehall|ragga|rocksteady|lovers rock|two tone|steppers|rockers|^ska$|dub poetry|digital dub|uk dub|^dub$'),
  ('Techno', 'techno', r'^(?!.*(house|breaks|trance)).*(techno|schranz|tekno|ebm|industrial$|basic channel)'),
  ('Trance', 'trance', r'trance|psytrance|psy chill'),
  ('Tech house & minimal', 'tech house', r'tech house|minimal|microhouse|click house|deep tech|clicks and cuts|^funky tech'),
  ('Hard dance', 'hard dance', r'^(?!.*(punk|post-hardcore)).*(hard(core| dance| bounce| house|style)|gabber|frenchcore|terrorcore|speedcore|rawstyle|jumpstyle|makina|donk|lento|uk bounce|scouse|early rave|nightcore)'),
  ('Garage & bass', 'uk garage', r'garage(?! rock)|2-step|dubstep|grime|bass|niche|uk funky|riddim|tearout|brostep|wonky|footwork|juke|jersey club|baltimore|halftime|trap'),
  ('Disco & funk', 'disco', r'disco(?! house)|boogie|^funk$|p-funk|hi-nrg|freestyle'),
  ('House', 'house', r'house|^balearic$'),
  ('Breaks & electro', 'breakbeat', r'break|big beat|electro(?!nic|clash| swing)|drexciya|broken beat'),
  ('Hip hop', 'hip hop', r'hip hop|boom bap|cloud rap|g-funk|phonk|turntablism|uk drill|lo-fi hip'),
  ('Soul, R&B & jazz', 'soul', r'soul|motown|stomper|rnb|jazz|blues$'),
  ('Afro & Latin', 'afro house', r'afro|amapiano|gqom|kuduro|kwaito|cumbia|dembow|reggaeton|moombah|batida|baile|guarachero|bhangra|tropical|arabic|global'),
  ('Chill & ambient', 'chillout', r'ambient|chill|downtempo|lounge|trip hop|new age|drone|vaporwave|slowcore|idm|glitch|leftfield|experimental'),
  ('Punk & metal', 'punk', r'punk(?!.*revival)|post-hardcore|metal|screamo|hardcore punk|emo|goth|deathrock'),
  ('Indie & rock', 'indie', r'rock|indie|grunge|britpop|shoegaze|madchester|baggy|wave$|new wave|post-|psychedelia|krautrock|kosmische|americana|country|folk|acoustic|alternative|jangle|pop punk|emo|singer|rockabilly'),
  ('Pop & electronic', 'electronic', r''),
];

String simpleFamilyOf(String genre) => simpleFamilies.firstWhere((f) => RegExp(f.$3).hasMatch(genre)).$1;
