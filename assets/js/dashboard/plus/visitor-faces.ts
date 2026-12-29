// Plausible Plus: which set of faces goes with a country, see visitor-identity.tsx.
// Every set is a broad mix of skin tones, hair and age. Countries with a very diverse
// population, unknown countries and everything not listed get the mixed set.

export const FACES_PER_GENDER = 24

const COUNTRIES: Record<string, string> = {
  'east-asia': 'CN HK MO TW JP KR KP MN SG KZ KG',
  'southeast-asia': 'MY BN ID TL TH VN KH MM LA PH GU PF NC',
  'south-asia': 'IN PK BD LK NP BT MV MU FJ',
  'middle-east':
    'TR IR AF SA AE QA KW BH OM YE IQ SY LB JO PS IL EG LY MA DZ TN EH UZ TJ TM AZ AM GE',
  africa:
    'NG GH LR SL GM SN CI ML GN BF BJ TG NE CM GA CG CD TD CF GW GQ ST MR SD SS KE TZ UG RW BI ET ER DJ SO ZA LS SZ ZW ZM MW MZ BW NA AO MG KM CV JM HT BS BB TT GP MQ',
  'latin-america': 'MX AR CO CL PE VE EC BO PY UY CR PA GT HN SV NI DO CU PR',
  europe:
    'DE LI AT CH NL BE LU MC IE IM JE GG GI MT ES AD PT IT SM VA PL CZ SK HU RO MD BG MK GR CY RS HR BA SI ME AL XK UA RU BY SE NO DK GL FO FI IS EE LV LT'
}

const REGION_OF_COUNTRY: Record<string, string> = {}
for (const [region, countries] of Object.entries(COUNTRIES)) {
  for (const code of countries.split(' ')) REGION_OF_COUNTRY[code] = region
}

export function faceUrl(
  countryCode: string | null | undefined,
  gender: 'f' | 'm',
  number: number
) {
  const region = REGION_OF_COUNTRY[countryCode ?? ''] ?? 'mixed'
  return `/images/plus/visitors/${region}/${gender}${number % FACES_PER_GENDER}.webp`
}
