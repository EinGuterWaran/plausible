import { existsSync } from 'fs'
import { join } from 'path'
import { FACES_PER_GENDER, faceUrl } from './visitor-faces'
import { randomName } from './visitor-names'
import { visitorIdentity } from './visitor-identity'

test('uses last names that fit the first name', () => {
  for (let i = 0; i < 40; i++) {
    expect(randomName('RU', 'f', [i, i])).toMatch(/a$/)
    expect(randomName('RU', 'm', [i, i])).not.toMatch(/a$/)
  }
})

test('writes multi-word names with spaces and has a name without a country', () => {
  for (const code of ['NL', 'SG', 'ZA', 'MA', null, 'XX']) {
    for (let i = 0; i < 40; i++) {
      expect(randomName(code, 'm', [i, i])).toMatch(/^[^_|]+ [^_|]+$/)
    }
  }
})

test('the same visitor always has the same name and face', () => {
  expect(visitorIdentity('123', 'DE')).toEqual(visitorIdentity('123', 'DE'))
  const names = new Set(
    Array.from({ length: 200 }, (_, i) => visitorIdentity(`${i}`, 'DE').name)
  )
  expect(names.size).toBeGreaterThan(150)
})

test('the face fits the country and every image exists', () => {
  expect(faceUrl('CN', 'f', 0)).toContain('/east-asia/f')
  expect(faceUrl('DE', 'm', 0)).toContain('/europe/m')
  for (const code of [null, 'XX', 'US']) {
    expect(faceUrl(code, 'f', 0)).toContain('/mixed/f')
  }
  for (const code of ['CN', 'TH', 'IN', 'TR', 'NG', 'MX', 'DE', 'US']) {
    for (const gender of ['f', 'm'] as const) {
      for (let i = 0; i < FACES_PER_GENDER; i++) {
        const file = join('../priv/static', faceUrl(code, gender, i))
        expect(existsSync(file)).toBe(true)
      }
    }
  }
})
