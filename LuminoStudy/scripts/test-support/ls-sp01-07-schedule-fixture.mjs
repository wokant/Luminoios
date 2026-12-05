import { createRequire } from 'node:module';
import { randomBytes, randomUUID } from 'node:crypto';

const backendRoot = process.env.LUMINO_BACKEND_ROOT;
if (!backendRoot || !process.env.DATABASE_URL) {
  throw new Error('The isolated backend root and database URL are required.');
}

const backendRequire = createRequire(`${backendRoot}/package.json`);
const { PrismaClient } = backendRequire('@prisma/client');
const argon2 = backendRequire('argon2');
const prisma = new PrismaClient();

async function main() {
  await prisma.$connect();
  const [identity] = await prisma.$queryRaw`
    SELECT current_database() AS database_name, current_user AS database_user,
      inet_server_port() AS server_port`;
  if (identity.database_name !== process.env.LUMINO_EXPECTED_DATABASE
    || identity.database_user !== process.env.LUMINO_EXPECTED_DATABASE_USER
    || Number(identity.server_port) !== 5432) {
    throw new Error('Fixture target did not match the run-owned PostgreSQL identity.');
  }

  const runKey = randomUUID();
  const password = randomBytes(32).toString('base64url');
  const email = `schedule-${runKey}@example.test`;
  const passwordHash = await argon2.hash(password, {
    type: argon2.argon2id,
    memoryCost: 65_536,
    timeCost: 3,
    parallelism: 1,
  });
  const school = await prisma.school.create({
    data: { name: 'Synthetic Schedule School', countryCode: 'CO', timezone: 'America/Bogota' },
  });
  const user = await prisma.user.create({
    data: {
      email,
      passwordHash,
      firstName: 'Synthetic',
      lastName: 'Mobile Student',
      status: 'ACTIVE',
    },
  });
  await prisma.schoolMembership.create({
    data: { userId: user.id, schoolId: school.id, status: 'ACTIVE' },
  });
  await prisma.userRole.create({
    data: { userId: user.id, schoolId: school.id, role: 'STUDENT' },
  });
  const student = await prisma.student.create({
    data: {
      schoolId: school.id,
      userId: user.id,
      firstName: 'Synthetic',
      lastName: 'Mobile Student',
    },
  });
  const teacherUser = await prisma.user.create({
    data: {
      email: `schedule-teacher-${runKey}@example.test`,
      passwordHash,
      firstName: 'Synthetic',
      lastName: 'Schedule Teacher',
      status: 'ACTIVE',
    },
  });
  const teacher = await prisma.teacher.create({
    data: { schoolId: school.id, userId: teacherUser.id },
  });
  const academicYear = await prisma.academicYear.create({
    data: {
      schoolId: school.id,
      name: `Synthetic ${runKey.slice(0, 8)}`,
      startsOn: new Date('2026-08-01T00:00:00.000Z'),
      endsOn: new Date('2027-05-31T00:00:00.000Z'),
      isCurrent: true,
    },
  });
  const classroom = await prisma.classroom.create({
    data: { academicYearId: academicYear.id, name: 'Synthetic Schedule 9A', gradeLevel: '9' },
  });
  const subject = await prisma.subject.create({
      data: { schoolId: school.id, name: 'Synthetic Mobile Mathematics', code: `SYN-${runKey.slice(0, 8)}` },
  });
  await prisma.enrollment.create({
    data: {
      studentId: student.id,
      classroomId: classroom.id,
      academicYearId: academicYear.id,
      status: 'ACTIVE',
    },
  });
  const assignment = await prisma.teachingAssignment.create({
    data: {
      schoolId: school.id,
      academicYearId: academicYear.id,
      classroomId: classroom.id,
      subjectId: subject.id,
      teacherId: teacher.id,
    },
  });
  const scheduleScenario = process.env.LUMINO_LS07_SCHEDULE_SCENARIO ?? 'populated';
  if (!['populated', 'empty-after-retry'].includes(scheduleScenario)) {
    throw new Error('The isolated Schedule fixture scenario is invalid.');
  }
  if (scheduleScenario === 'populated') {
    await prisma.scheduleEntry.create({
      data: {
        classroomId: classroom.id,
        teachingAssignmentId: assignment.id,
        dayOfWeek: 1,
        startsAt: new Date('1970-01-01T08:00:00.000Z'),
        endsAt: new Date('1970-01-01T09:00:00.000Z'),
        room: 'Synthetic Mobile Room 9A',
      },
    });
  }

  // The credentials exist only in this process channel and are never written to evidence.
  process.stdout.write(JSON.stringify({
    email,
    password,
    schoolTimezone: 'America/Bogota',
    dayOfWeek: 1,
    startsAtCivil: '08:00',
    endsAtCivil: '09:00',
    studentLabel: 'Synthetic Mobile Student',
    subjectLabel: 'Synthetic Mobile Mathematics',
    roomLabel: 'Synthetic Mobile Room 9A',
    scheduleScenario,
  }));
}

main()
  .catch(() => {
    process.stderr.write('Synthetic Schedule fixture setup failed; sensitive values were suppressed.\n');
    process.exitCode = 1;
  })
  .finally(async () => prisma.$disconnect());
