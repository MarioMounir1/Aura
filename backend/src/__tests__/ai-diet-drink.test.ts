import { parseAndValidateResponse } from "../services/ai.service";

const plate = { is_food: true, calories: 650, protein: 45, carbs: 70, fats: 20 };
const parse = (dish_name: string) => parseAndValidateResponse({ ...plate, dish_name });

describe("diet drink sanitizer", () => {
  it.each([
    "Chicken Curry with White Rice and Coca-Cola Zero Sugar",
    "Cheeseburger & Diet Coke",
    "Grilled Chicken, Pepsi Max",
    "Mexican Light Burrito",
  ])("keeps the food's calories for %s", (name) => {
    expect(parse(name)).toMatchObject({ calories: 650, protein: 45, carbs: 70, fats: 20 });
  });

  it.each(["Coca-Cola Zero Sugar", "Diet Coke", "Pepsi Max can"])("zeroes %s on its own", (name) => {
    expect(parse(name)).toMatchObject({ calories: 1, protein: 0, carbs: 0, fats: 0 });
  });
});
