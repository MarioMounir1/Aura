// Open Food Facts lists nutrients per 100 g; the app logs per serving
const create = jest.fn(async (..._a: unknown[]) => ({ id: 'new' }));
jest.mock('../services/prisma.service', () => ({
  __esModule: true,
  default: {
    foodItem: {
      findMany: async () => [],
      count: async () => 0,
      findFirst: async () => null,
      create: (...a: unknown[]) => create(...a),
    },
  },
}));
jest.mock('../services/ai.service', () => ({}));

import { searchFoods } from '../controllers/food.controller';

afterEach(() => jest.restoreAllMocks());

async function search(q: string, product: object) {
  jest.spyOn(console, 'log').mockImplementation(() => undefined);
  jest
    .spyOn(global, 'fetch')
    .mockResolvedValue(new Response(JSON.stringify({ hits: [{ code: '1', product_name: q, ...product }] })));
  const res = { status: jest.fn().mockReturnThis(), json: jest.fn() };
  await searchFoods({ query: { q } } as never, res as never);
  return res.json.mock.calls[0][0].items[0];
}

describe('searchFoods', () => {
  it('gives calories for the serving it names', async () => {
    const item = await search('alfredo', {
      serving_quantity: '340',
      nutriments: { 'energy-kcal_100g': 156, proteins_100g: 10, carbohydrates_100g: 12, fat_100g: 5 },
    });
    expect(item).toMatchObject({ servingSize: 340, calories: 530.4, protein: 34, carbs: 40.8, fats: 17 });
    expect((create.mock.calls[0][0] as { data: object }).data).toMatchObject({ calories: 530.4, dataSource: 'open_food_facts' });
  });

  it('uses 100 g when no serving is given, and reads plain energy as kJ', async () => {
    const item = await search('plain', { nutriments: { energy_100g: 418.4 } });
    expect(item).toMatchObject({ servingSize: 100, calories: 100, protein: 0 });
  });
});
