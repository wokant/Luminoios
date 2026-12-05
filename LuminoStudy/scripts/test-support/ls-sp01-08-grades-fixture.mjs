import { createRequire } from 'node:module';
import { randomBytes, randomUUID } from 'node:crypto';

const backendRoot = process.env.LUMINO_BACKEND_ROOT;
if (!backendRoot || !process.env.DATABASE_URL) throw new Error('The isolated backend root and database URL are required.');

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
  const user = await prisma.user.create({
    data: { email: `grades-${runKey}@example.test`, passwordHash, firstName: 'Synthetic', lastName: 'Mobile Student', status: 'ACTIVE' },
  });
  await prisma.schoolMembership.create({ data: { userId: user.id, schoolId: school.id, status: 'ACTIVE' } });
  await prisma.userRole.create({ data: { userId: user.id, schoolId: school.id, role: 'STUDENT' } });
  const student = await prisma.student.create({ data: { schoolId: school.id, userId: user.id, firstName: 'Synthetic', lastName: 'Mobile Student' } });
  const teacherUser = await prisma.user.create({
    data: { email: `grades-teacher-${runKey}@example.test`, passwordHash, firstName: 'Synthetic', lastName: 'Grades Teacher', status: 'ACTIVE' },
  });
  const teacher = await prisma.teacher.create({ data: { schoolId: school.id, userId: teacherUser.id } });
  const year = await prisma.academicYear.create({
    data: { schoolId: school.id, name: 'Synthetic School Year 2026', startsOn: new Date('2026-08-01T00:00:00Z'), endsOn: new Date('2027-05-31T00:00:00Z'), isCurrent: true },
  });
  const period = await prisma.academicPeriod.create({
    data: { academicYearId: year.id, name: 'Synthetic Period 1', order: 1, startsOn: new Date('2026-08-01T00:00:00Z'), endsOn: new Date('2026-12-20T00:00:00Z') },
  });
  const classroom = await prisma.classroom.create({ data: { academicYearId: year.id, name: 'Synthetic Mobile 9A', gradeLevel: '9' } });
  const subject = await prisma.subject.create({ data: { schoolId: school.id, name: 'Synthetic Mobile Mathematics', code: `GR-${runKey.slice(0, 8)}` } });
  const enrollment = await prisma.enrollment.create({ data: { studentId: student.id, classroomId: classroom.id, academicYearId: year.id, status: 'ACTIVE' } });
  const assignment = await prisma.teachingAssignment.create({
    data: { schoolId: school.id, academicYearId: year.id, classroomId: classroom.id, subjectId: subject.id, teacherId: teacher.id },
  });
  const scale = await prisma.gradingScale.create({
    data: { schoolId: school.id, name: `Synthetic scale ${runKey.slice(0, 8)}`, minimum: 0, maximum: 5, passingScore: 3 },
  });
  const assessment = await prisma.assessment.create({
    data: { teachingAssignmentId: assignment.id, academicPeriodId: period.id, gradingScaleId: scale.id, name: 'Synthetic Mobile Quiz 1', weight: 100, maxScore: 5 },
  });
  await prisma.grade.create({
    data: { assessmentId: assessment.id, enrollmentId: enrollment.id, score: 4.5, comment: 'Synthetic pedagogical feedback for the mobile student.', recordedByUserId: teacherUser.id },
  });

  process.stdout.write(JSON.stringify({
    email: user.email,
    password,
    schoolLabel: 'Synthetic Mobile School',
    academicPeriodId: period.id,
    academicPeriodLabel: period.name,
    assessmentLabel: 'Synthetic Mobile Quiz 1',
    scoreLabel: '4.5 / 5',
    commentLabel: 'Synthetic pedagogical feedback for the mobile student.',
  }));
}

main()
  .catch(() => {
    process.stderr.write('Synthetic Grades fixture setup failed; sensitive values were suppressed.\n');
    process.exitCode = 1;
  })
  .finally(async () => prisma.$disconnect());
