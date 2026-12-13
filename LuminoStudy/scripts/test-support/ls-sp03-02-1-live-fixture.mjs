import { createRequire } from 'node:module';
import { randomBytes, randomUUID } from 'node:crypto';

const backendRoot = process.env.LUMINO_BACKEND_ROOT;
const expectedDatabase = process.env.LUMINO_EXPECTED_DATABASE;
const expectedUser = process.env.LUMINO_EXPECTED_DATABASE_USER;
if (!backendRoot || !process.env.DATABASE_URL || !/^lumino_ls03021_[a-f0-9]{16}$/.test(expectedDatabase ?? '')
  || expectedUser !== expectedDatabase) {
  throw new Error('The isolated LS-SP03-02.1 fixture database identity is required.');
}

const backendRequire = createRequire(`${backendRoot}/package.json`);
const { PrismaClient, Prisma } = backendRequire('@prisma/client');
const argon2 = backendRequire('argon2');
const prisma = new PrismaClient();
const password = randomBytes(32).toString('base64url');
const runKey = randomUUID();

async function account(email, firstName, lastName, role, schoolId) {
  const user = await prisma.user.create({ data: {
    email,
    passwordHash: await argon2.hash(password, { type: argon2.argon2id, memoryCost: 65_536, timeCost: 3, parallelism: 1 }),
    firstName, lastName, status: 'ACTIVE',
  } });
  await prisma.schoolMembership.create({ data: { userId: user.id, schoolId, status: 'ACTIVE' } });
  await prisma.userRole.create({ data: { userId: user.id, schoolId, role } });
  return user;
}

async function main() {
  await prisma.$connect();
  const [identity] = await prisma.$queryRaw`SELECT current_database() AS database_name, current_user AS database_user, inet_server_port() AS server_port`;
  if (identity.database_name !== expectedDatabase || identity.database_user !== expectedUser || Number(identity.server_port) !== 5432) {
    throw new Error('Fixture target did not match this run-owned PostgreSQL identity.');
  }

  const school = await prisma.school.create({ data: { name: 'Synthetic Mobile School', countryCode: 'CO', timezone: 'America/Bogota' } });
  const otherSchool = await prisma.school.create({ data: { name: `Synthetic Other School ${runKey.slice(0, 8)}`, countryCode: 'CO', timezone: 'America/Bogota' } });
  const student = await account(`student-${runKey}@example.test`, 'Synthetic', 'Mobile Student', 'STUDENT', school.id);
  const guardian = await account(`guardian-${runKey}@example.test`, 'Synthetic', 'Mobile Guardian', 'GUARDIAN', school.id);
  const teacherUser = await account(`teacher-${runKey}@example.test`, 'Synthetic', 'Mobile Teacher', 'TEACHER', school.id);
  const studentRecord = await prisma.student.create({ data: { schoolId: school.id, userId: student.id, firstName: 'Synthetic', lastName: 'Mobile Student' } });
  const teacher = await prisma.teacher.create({ data: { schoolId: school.id, userId: teacherUser.id } });
  await prisma.studentGuardian.create({ data: {
    studentId: studentRecord.id, guardianUserId: guardian.id, relationship: 'LEGAL_GUARDIAN',
    isAuthorized: true, authorizedAt: new Date(), authorizedByUserId: teacherUser.id,
  } });
  const year = await prisma.academicYear.create({ data: {
    schoolId: school.id, name: 'Synthetic School Year 2026',
    startsOn: new Date('2026-08-01T00:00:00.000Z'), endsOn: new Date('2027-05-31T00:00:00.000Z'), isCurrent: true,
  } });
  const period = await prisma.academicPeriod.create({ data: {
    academicYearId: year.id, name: 'Synthetic Period 1', order: 1,
    startsOn: new Date('2026-08-01T00:00:00.000Z'), endsOn: new Date('2026-12-20T00:00:00.000Z'),
  } });
  const classroom = await prisma.classroom.create({ data: { academicYearId: year.id, name: 'Synthetic Mobile 9A', gradeLevel: '9' } });
  const subject = await prisma.subject.create({ data: { schoolId: school.id, name: 'Synthetic Mobile Mathematics', code: `SYN-${runKey.slice(0, 8)}` } });
  const enrollment = await prisma.enrollment.create({ data: { studentId: studentRecord.id, classroomId: classroom.id, academicYearId: year.id, status: 'ACTIVE' } });
  const assignment = await prisma.teachingAssignment.create({ data: { schoolId: school.id, academicYearId: year.id, classroomId: classroom.id, subjectId: subject.id, teacherId: teacher.id } });
  await prisma.scheduleEntry.create({ data: {
    classroomId: classroom.id, teachingAssignmentId: assignment.id, dayOfWeek: 1,
    startsAt: new Date('1970-01-01T08:00:00.000Z'), endsAt: new Date('1970-01-01T09:00:00.000Z'), room: 'Synthetic Mobile Room 9A',
  } });
  const scale = await prisma.gradingScale.create({ data: { schoolId: school.id, name: 'Synthetic Mobile Five Point Scale', minimum: 0, maximum: 5, passingScore: 3 } });
  const assessment = await prisma.assessment.create({ data: {
    teachingAssignmentId: assignment.id, academicPeriodId: period.id, gradingScaleId: scale.id,
    name: 'Synthetic Mobile Quiz 1', weight: new Prisma.Decimal('100'), maxScore: new Prisma.Decimal('5'),
  } });
  await prisma.grade.create({ data: {
    assessmentId: assessment.id, enrollmentId: enrollment.id, score: new Prisma.Decimal('4.5'),
    comment: 'Synthetic pedagogical feedback for the mobile student.', recordedByUserId: teacherUser.id,
  } });
  const task = await prisma.task.create({ data: {
    teachingAssignmentId: assignment.id, academicPeriodId: period.id, gradingScaleId: scale.id,
    createdByUserId: teacherUser.id, title: 'Synthetic Mobile Workbook Task', description: 'Synthetic work for the mobile scenario.',
    dueAt: new Date('2026-12-15T23:59:00.000Z'), maxScore: new Prisma.Decimal('5'), status: 'PUBLISHED',
  } });
  await prisma.taskSubmission.create({ data: {
    taskId: task.id, enrollmentId: enrollment.id, content: 'Synthetic private submission, excluded from student response.',
    submittedAt: new Date('2026-12-01T14:00:00.000Z'), status: 'SUBMITTED',
  } });
  await prisma.schoolEvent.create({ data: {
    schoolId: school.id, createdByUserId: teacherUser.id, title: 'Synthetic Mobile Science Fair',
    description: 'Synthetic academic event.', startsAt: new Date('2026-12-20T14:00:00.000Z'),
    endsAt: new Date('2026-12-20T16:00:00.000Z'), location: 'Synthetic Mobile Auditorium', status: 'PUBLISHED',
    audiences: { create: { teachingAssignmentId: assignment.id } },
  } });
  await prisma.attendanceRecord.create({ data: {
    schoolId: school.id, teachingAssignmentId: assignment.id, enrollmentId: enrollment.id,
    attendanceDate: new Date('2026-12-01T00:00:00.000Z'), status: 'ABSENT',
    note: 'Synthetic mobile attendance note.', recordedByUserId: teacherUser.id,
  } });

  process.stdout.write(JSON.stringify({
    email: student.email, guardianEmail: guardian.email, password,
    schoolId: school.id, otherSchoolId: otherSchool.id, studentId: studentRecord.id,
    schoolLabel: school.name, academicYearLabel: 'Synthetic School Year 2026', academicPeriodLabel: 'Synthetic Period 1',
    subjectLabel: 'Synthetic Mobile Mathematics', roomLabel: 'Synthetic Mobile Room 9A',
  }));
}

main().catch(() => {
  process.stderr.write('Synthetic LS-SP03-02.1 fixture setup failed; sensitive values were suppressed.\n');
  process.exitCode = 1;
}).finally(async () => prisma.$disconnect());
