const { PrismaClient } = require('@prisma/client');
const prisma = new PrismaClient();

async function run() {
  try {
    await prisma.$executeRawUnsafe(`DROP INDEX IF EXISTS "unique_telefon" CASCADE;`);
    console.log("Index dropped successfully.");
  } catch(e) {
    console.error("Error dropping index:", e);
  } finally {
    await prisma.$disconnect();
  }
}
run();
