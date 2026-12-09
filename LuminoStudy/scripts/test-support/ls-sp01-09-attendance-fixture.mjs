import { createRequire } from 'node:module';
import { randomBytes, randomUUID } from 'node:crypto';

const backendRoot = process.env.LUMINO_BACKEND_ROOT;
if (!backendRoot || !process.env.DATABASE_URL) throw new Error('The isolated Backend root and database URL are required.');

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
  const passwordHash = await argon2.hash(password, { type: argon2.argon2id, memoryCost: 65_536, timeCost: 3, parallelism: 1 });
  const school = await prisma.school.create({ data: { name: 'Synthetic Mobile School', countryCode: 'CO', timezone: 'America/Bogota' } });
  const studentUser = await prisma.user.create({
    data: { email: `attendance-${runKey}@example.test`, passwordHash, firstName: 'Synthetic', lastName: 'Mobile Student', status: 'ACTIVE' },
  });
  await prisma.schoolMembership.create({ data: { userId: studentUser.id, schoolId: school.id, status: 'ACTIVE' } });
  await prisma.userRole.create({ data: { userId: studentUser.id, schoolId: school.id, role: 'STUDENT' } });
  const student = await prisma.student.create({ data: { schoolId: school.id, userId: studentUser.id, firstName: 'Synthetic', lastName: 'Mobile Student' } });
  const teacherUser = await prisma.user.create({
    data: { email: `attendance-teacher-${runKey}@example.test`, passwordHash, firstName: 'Synthetic', lastName: 'Attendance Teacher', status: 'ACTIVE' },
  });
  const teacher = await prisma.teacher.create({ data: { schoolId: school.id, userId: teacherUser.id } });
  const academicYear = await prisma.academicYear.create({
    data: { schoolId: school.id, name: 'Synthetic School Year 2026', startsOn: new Date('2026-08-01T00:00:00.000Z'), endsOn: new Date('2027-05-31T00:00:00.000Z'), isCurrent: true },
  });
  const period = await prisma.academicPeriod.create({
    data: { academicYearId: academicYear.id, name: 'Synthetic Attendance Period 1', order: 1, startsOn: new Date('2026-08-01T00:00:00.000Z'), endsOn: new Date('2026-12-20T00:00:00.000Z') },
  });
  if (process.argv.includes('--multiple-attendance-periods')) {
    await prisma.academicPeriod.create({
      data: { academicYearId: academicYear.id, name: 'Synthetic Attendance Period 2', order: 2, startsOn: new Date('2027-01-15T00:00:00.000Z'), endsOn: new Date('2027-05-31T00:00:00.000Z') },
    });
  }
  const classroom = await prisma.classroom.create({ data: { academicYearId: academicYear.id, name: 'Synthetic Mobile 9A', gradeLevel: '9' } });
  const subject = await prisma.subject.create({ data: { schoolId: school.id, name: 'Synthetic Attendance Mathematics', code: `AT-${runKey.slice(0, 8)}` } });
  const enrollment = await prisma.enrollment.create({ data: { studentId: student.id, classroomId: classroom.id, academicYearId: academicYear.id, status: 'ACTIVE' } });
  const assignment = await prisma.teachingAssignment.create({
    data: { schoolId: school.id, academicYearId: academicYear.id, classroomId: classroom.id, subjectId: subject.id, teacherId: teacher.id },
  });
  const note = 'Synthetic attendance note.';
  await prisma.attendanceRecord.create({
    data: { schoolId: school.id, teachingAssignmentId: assignment.id, enrollmentId: enrollment.id, attendanceDate: new Date('2026-12-02T00:00:00.000Z'), status: 'ABSENT', note, recordedByUserId: teacherUser.id },
  });

  process.stdout.write(JSON.stringify({
    email: studentUser.email,
    password,
    schoolLabel: 'Synthetic Mobile School',
    role: 'STUDENT',
    academicYearId: academicYear.id,
    academicPeriodId: period.id,
    academicPeriodLabel: period.name,
    classroomLabel: classroom.name,
    subjectLabel: subject.name,
    attendanceDate: '2026-12-02',
    dayOfWeek: 'Tuesday',
    status: 'ABSENT',
    note,
    summary: { total: 1, present: 0, absent: 1, late: 0, justified: 0, attendancePercentage: 0 },
  }));
}

main()
  .catch(() => {
    process.stderr.write('Synthetic Attendance fixture setup failed; sensitive values were suppressed.\n');
    process.exitCode = 1;
  })
  .finally(async () => prisma.$disconnect());
