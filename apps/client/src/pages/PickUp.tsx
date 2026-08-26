import pickUpImage from '../assets/pickup.png'

const features = [
  {
    title: 'Open cargo bed',
    description: 'An open rear bed carries bulky, dirty, or oversized loads that would never fit in a trunk.',
  },
  {
    title: 'Towing and hauling capability',
    description: 'Heavy-duty frames and powerful drivetrains let pick-ups tow trailers, boats, and equipment with ease.',
  },
  {
    title: 'Durable body-on-frame construction',
    description: 'A separate ladder frame adds strength and durability for demanding work and off-road use.',
  },
  {
    title: 'High ground clearance',
    description: 'Raised suspension keeps the underbody clear of obstacles on job sites, trails, and rough roads.',
  },
]

const comparisonRows = [
  { aspect: 'Fuel economy', sedan: 'High', suv: 'Medium', pickUp: 'Low' },
  { aspect: 'Comfort', sedan: 'Medium', suv: 'High', pickUp: 'Medium' },
  { aspect: 'Handling', sedan: 'High', suv: 'Medium', pickUp: 'Low' },
  { aspect: 'Cargo capacity', sedan: 'Low', suv: 'High', pickUp: 'High' },
]

function PickUp() {
  return (
    <div className="mx-auto max-w-3xl px-6 py-10 text-slate-100">
      <img
        src={pickUpImage}
        alt="Pick-up truck"
        className="mx-auto h-auto w-full max-w-xl rounded-lg shadow-lg"
      />

      <h1 className="mt-8 text-3xl font-bold text-white">The Pick-up</h1>
      <p className="mt-2 text-slate-300">
        Pick-up trucks pair rugged, body-on-frame construction with an open cargo bed built for
        work and play. With strong towing and hauling capability and generous ground clearance,
        pick-ups are built for job sites, trailers, and rough terrain.
      </p>

      <h2 className="mt-8 text-xl font-semibold text-white">Key features</h2>
      <ul className="mt-3 space-y-3">
        {features.map(({ title, description }) => (
          <li
            key={title}
            className="rounded-md bg-slate-800 px-4 py-3"
          >
            <span className="font-medium text-white">{title}: </span>
            <span className="text-slate-300">{description}</span>
          </li>
        ))}
      </ul>

      <h2 className="mt-8 text-xl font-semibold text-white">Sedan vs. SUV vs. Pick-up</h2>
      <div className="mt-3 overflow-x-auto">
        <table className="w-full border-collapse overflow-hidden rounded-md text-left text-sm">
          <thead>
            <tr className="bg-slate-700 text-white">
              <th className="px-4 py-2 font-semibold">Aspect</th>
              <th className="px-4 py-2 font-semibold">Sedan</th>
              <th className="px-4 py-2 font-semibold">SUV</th>
              <th className="px-4 py-2 font-semibold">Pick-up</th>
            </tr>
          </thead>
          <tbody>
            {comparisonRows.map(({ aspect, sedan, suv, pickUp }, index) => (
              <tr
                key={aspect}
                className={index % 2 === 0 ? 'bg-slate-800' : 'bg-slate-900'}
              >
                <td className="px-4 py-2 font-medium text-white">{aspect}</td>
                <td className="px-4 py-2 text-slate-300">{sedan}</td>
                <td className="px-4 py-2 text-slate-300">{suv}</td>
                <td className="px-4 py-2 text-slate-300">{pickUp}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  )
}

export default PickUp
