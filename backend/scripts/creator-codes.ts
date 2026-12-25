// Create, switch off and count creator codes.
//   npm run creator-codes                      show every code with its totals
//   npm run creator-codes -- add SARA30 "Sara" create a code
//   npm run creator-codes -- off SARA30        stop a code (its totals stay)
//   npm run creator-codes -- on SARA30         start it again
import "dotenv/config";
import prisma from "../src/services/prisma.service";
import { normalizeCode } from "../src/services/creator-code.service";

async function main() {
  const [action = "list", rawCode, ...name] = process.argv.slice(2);
  console.log(`Database: ${new URL(process.env.DATABASE_URL ?? "").hostname}`);

  if (action !== "list") {
    const code = normalizeCode(rawCode);
    if (!code) throw new Error("A code is 3 to 20 letters or digits, like SARA30.");
    if (action === "add") {
      const creatorName = name.join(" ").trim();
      if (!creatorName) throw new Error('Add the creator\'s name too: add SARA30 "Sara"');
      if (await prisma.creatorCode.findUnique({ where: { code } })) throw new Error(`${code} already exists.`);
      await prisma.creatorCode.create({ data: { code, creatorName } });
    } else if (action === "off" || action === "on") {
      const { count } = await prisma.creatorCode.updateMany({ where: { code }, data: { isActive: action === "on" } });
      if (!count) throw new Error(`There is no code ${code}.`);
    } else {
      throw new Error("Use add, off, on, or nothing to see the list.");
    }
  }

  const codes = await prisma.creatorCode.findMany({
    orderBy: { createdAt: "asc" },
    include: { uses: { select: { paidAt: true } } },
  });
  console.table(
    codes.map((c) => ({
      code: c.code,
      creator: c.creatorName,
      active: c.isActive ? "yes" : "no",
      entered: c.uses.length,
      paid: c.uses.filter((u) => u.paidAt).length,
    }))
  );
}

main()
  .catch((err) => {
    console.error(err instanceof Error ? err.message : err);
    process.exitCode = 1;
  })
  .finally(() => prisma.$disconnect());
