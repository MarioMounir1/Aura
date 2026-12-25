// Saving the profile must not undo the diet plan the user picked
process.env.JWT_SECRET = 'test-secret';
const findUnique = jest.fn();
const update = jest.fn();
jest.mock('../services/prisma.service', () => ({
  __esModule: true,
  default: { user: { findUnique: (...a: unknown[]) => findUnique(...a), update: (...a: unknown[]) => update(...a) } },
}));
import { updateProfile } from '../controllers/profile.controller';

const body = { weightKg: 80, heightCm: 180, age: 30, gender: 'male', activityLevel: 'moderate', goal: 'lose', targetWeightKg: 75 };
const keto = { dailyCalorieGoal: 2000, proteinGoal: 150, carbsGoal: 50, fatsGoal: 133 };
const standard = { dailyCalorieGoal: 2000, proteinGoal: 160, carbsGoal: 214, fatsGoal: 56 };

async function save(current: object, sent: object) {
  findUnique.mockResolvedValue({ id: 'u1', ...current });
  update.mockResolvedValue({});
  const res: any = { status: jest.fn().mockReturnThis(), json: jest.fn() };
  await updateProfile({ user: { id: 'u1' }, body: sent } as any, res);
  expect(res.status).toHaveBeenCalledWith(200);
  return update.mock.calls[0][0].data;
}
beforeEach(() => jest.clearAllMocks());

it('keeps the picked split when the calories stay the same', async () => {
  expect(await save({ ...body, ...keto }, { ...body, name: 'New', dailyCalorieGoal: 2000 })).toMatchObject(keto);
});
it('keeps the goals when only the name or language is saved', async () => {
  expect(await save({ ...body, ...keto }, { language: 'ar' })).toMatchObject(keto);
});
it('scales the picked split to a new calorie goal', async () => {
  expect(await save({ ...body, ...keto }, { dailyCalorieGoal: 1800 }))
    .toMatchObject({ dailyCalorieGoal: 1800, proteinGoal: 135, carbsGoal: 45, fatsGoal: 120 });
});
it('uses the numbers of a new plan as sent', async () => {
  const plan = { dailyCalorieGoal: 1900, proteinGoal: 190, carbsGoal: 140, fatsGoal: 64 };
  expect(await save({ ...body, ...keto }, { goal: 'lose', ...plan })).toMatchObject(plan);
});
it('still recalculates the standard split', async () => {
  const data = await save({ ...body, ...standard }, { weightKg: 90, dailyCalorieGoal: 2000 });
  expect(data.proteinGoal).toBe(180);
});
it('calculates goals when the profile is first completed', async () => {
  const data = await save({ dailyCalorieGoal: 2000, proteinGoal: 150, carbsGoal: 200, fatsGoal: 65 }, body);
  expect(data).toMatchObject({ dailyCalorieGoal: 2259, proteinGoal: 160 });
});
