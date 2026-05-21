const { PrismaClient } = require('@prisma/client');
const prisma = new PrismaClient();

async function main() {
  const allBakimKaydi = await prisma.bakim_kaydi.findMany({
    select: {
      bakim_id: true,
      sorumlu_id: true,
      bakim_maliyet: true
    }
  });

  const countWithSorumlu = allBakimKaydi.filter(b => b.sorumlu_id !== null).length;
  const countWithoutSorumlu = allBakimKaydi.filter(b => b.sorumlu_id === null).length;

  console.log(`Total records: ${allBakimKaydi.length}`);
  console.log(`Records with sorumlu_id NOT NULL: ${countWithSorumlu}`);
  console.log(`Records with sorumlu_id NULL: ${countWithoutSorumlu}`);
  
  if (countWithSorumlu > 0) {
     console.log("Records with sorumlu_id:", allBakimKaydi.filter(b => b.sorumlu_id !== null));
  }
}

main()
  .catch(e => console.error(e))
  .finally(async () => {
    await prisma.$disconnect();
  });
